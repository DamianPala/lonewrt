"""Render the rootfs overlay (ImageBuilder FILES) for one build profile.

Run by build.sh as `python3 -I src/render.py ...`. Parses profiles/<name>.conf without executing it
(SPEC R3), resolves empty passwords from the password card or draws new ones (SPEC R33), copies
src/files, fills in the @KEY@ placeholders, adds the weekly balance cron job when the profile has
notifications and a balance threshold (SPEC R35) and the heartbeat job when the profile has a ping
address (SPEC R42), the profile's SSH key files merged with its SSH_KEYS (SPEC R61) and
/etc/lw-build with the release version of the VERSION file (SPEC R3b, R7b), the operator preset of
the profile's OP_ keys, judged by the image's own reader (SPEC R47d), fills an empty TIMEZONE
from ZONENAME with the configurator's zone table (SPEC R3c), sets file modes and
checks every shell script with busybox `sh -n` (SPEC R6). With TS_ENABLED=1 it also adds the tree
src/files-tailscale and the file of the auth key (SPEC R63, R64b).
Errors name the key, line or file, never a profile value.
"""

import argparse
import base64
import hashlib
import json
import re
import secrets
import shutil
import struct
import subprocess
import sys
import tempfile
from datetime import UTC, datetime
from pathlib import Path

# R105: older profiles inherit these values from generic.conf.
DEFAULT_IF_MISSING = {
    "WIFI_STEERING",
    "WIFI_BAND_STEERING",
    "WIFI_BAND_STEERING_MIN_DBM",
    "WIFI_ROAM_START_DBM",
    "WIFI_ROAM_DIFF_DB",
    "WIFI_STEER_AGGRESSIVENESS",
    # R132a: a profile without the key builds as with 0, and says so
    "SMS_REMOTE_SIM",
}

MAY_BE_EMPTY = {
    "WIFI_KEY",
    "ROOT_PASSWORD",
    "ROOT_PASSWORD_HASH",
    "WWAN_APN",
    "WWAN_AUTH",
    "WWAN_USERNAME",
    "WWAN_PASSWORD",
    "WWAN_PIN",
    "LTE_BANDS",
    "LTE_QUALITY_SKIP",
    "WG_PRIVATE_KEY",
    "WG_ADDRESS",
    "WG_PEER_PUBLIC_KEY",
    "WG_ENDPOINT_HOST",
    "WG_ENDPOINT_PORT",
    "WG_ALLOWED_IPS",
    "WG_KEEPALIVE",
    "TS_AUTHKEY",
    "TG_BOT_TOKEN",
    "TG_CHAT_ID",
    "LOW_BALANCE",
    "HC_PING_URL",
    "SMS_ADMINS",
    "SSH_KEYS",
    "TIMEZONE",
    "OP_MCCMNC",
    "OP_NAME",
    "OP_CURRENCY",
    "OP_BALANCE_QUERY_NUMBER",
    "OP_BALANCE_QUERY_TEXT",
    "OP_BALANCE_REPLY_FROM",
    "OP_BALANCE_REPLY_PATTERN",
    "OP_SHORT_CODES",
}
# The operator preset a profile carries (SPEC R47d): OP_MCCMNC names the data file, the others are
# its lines, profile key and key of the file, in the order they are written
PRESET_FILE_KEY = "OP_MCCMNC"
PRESET_KEYS = (
    ("OP_NAME", "OPERATOR_NAME"),
    ("OP_CURRENCY", "CURRENCY"),
    ("OP_BALANCE_QUERY_NUMBER", "BALANCE_QUERY_NUMBER"),
    ("OP_BALANCE_QUERY_TEXT", "BALANCE_QUERY_TEXT"),
    ("OP_BALANCE_REPLY_FROM", "BALANCE_REPLY_FROM"),
    ("OP_BALANCE_REPLY_PATTERN", "BALANCE_REPLY_PATTERN"),
    ("OP_SHORT_CODES", "SHORT_CODES"),
)
PRESET_OPTIONAL = "OP_SHORT_CODES"
PRESET_DIR = "usr/share/lw/operators"
# Run by the shell of the sh -n check: the image's own reader of preset files judges the file, and
# says in one line why not. $1 is operators.sh, $2 the file.
PRESET_CHECK = """. "$1" || exit 3
if ! nt_p_read "$2"; then printf 'read %s\\n' "$NT_P_ERR"; exit 1; fi
if ! nt_p_compile "$NT_P_PAT"; then echo pattern; exit 1; fi
"""
NOTIFY_KEYS = ("TG_BOT_TOKEN", "TG_CHAT_ID")
# Weekly balance check (SPEC R35), only in images with notifications and a threshold
BALANCE_CRON = "0 10 * * 1 /usr/sbin/lw-notify balance"
# Heartbeat to healthchecks.io every 5 minutes (SPEC R42), only in images whose profile has the URL
HEARTBEAT_CRON = "*/5 * * * * /usr/sbin/lw-heartbeat"
REQUIRED_WHEN_WG_ENABLED = (
    "WG_PRIVATE_KEY",
    "WG_ADDRESS",
    "WG_PEER_PUBLIC_KEY",
    "WG_ENDPOINT_HOST",
)
# Files only a tailscale image has (SPEC R63, "Obraz bez Tailscale"): the tree is copied over the
# overlay when TS_ENABLED is 1 and never otherwise. build.sh takes the config file as the marker of
# a tailscale image, so it parses no profile for that.
TS_TREE = "files-tailscale"
TS_CONFIG_REL = "etc/config/tailscale"
# R64b: the auth key is in the image in this one file, root only; zz-lw-config does not carry it
TS_KEY_REL = "etc/tailscale/lw-authkey"
# R66: an API token or an OAuth client secret is not an auth key (D141)
TS_REFUSED_KEY_PREFIXES = ("tskey-api-", "tskey-client-")
# R67b: the LANs of many homes, where a route into the router's LAN collides with the owner's own
TS_COMMON_LAN_PREFIXES = ("192.168.0.0/24", "192.168.1.0/24")

IPV4 = r"(?:(?:25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])\.){3}(?:25[0-5]|2[0-4][0-9]|1?[0-9]?[0-9])"
CIDR_LIST = rf"{IPV4}/[0-9]{{1,2}}(?: {IPV4}/[0-9]{{1,2}})*"
WG_KEY = r"[A-Za-z0-9+/]{43}="
PASSWORD = r"[\x20-\x7e]{8,63}"
# What a non-empty value must look like; keys not listed take any text without a single quote.
FORMATS = {
    "HOSTNAME": r"[A-Za-z0-9][A-Za-z0-9-]{0,62}",
    "LAN_IP": IPV4,
    "WIFI_SSID": r"[^\x00-\x1f]{1,32}",
    "WIFI_KEY": PASSWORD,
    "WIFI_COUNTRY": r"[A-Z]{2}",
    "WIFI_CHANNEL_2G": r"auto|[0-9]{1,3}",
    "WIFI_CHANNEL_5G": r"auto|[0-9]{1,3}",
    "WIFI_HTMODE_2G": r"[A-Z0-9+-]{2,10}",
    "WIFI_HTMODE_5G": r"[A-Z0-9+-]{2,10}",
    "WIFI_BAND_STEERING_MIN_DBM": r"-[1-9][0-9]",
    "WIFI_ROAM_START_DBM": r"-[1-9][0-9]",
    "WIFI_ROAM_DIFF_DB": r"[1-9][0-9]?",
    "WIFI_STEER_AGGRESSIVENESS": r"[0-9]",
    "ROOT_PASSWORD": PASSWORD,
    "ROOT_PASSWORD_HASH": r"\$[A-Za-z0-9./$]+",
    "WWAN_AUTH": r"none|pap|chap|both",
    # a secret: the SIM's PIN, the `pincode` of the interface wwan (SPEC R13e)
    "WWAN_PIN": r"[0-9]{4,8}",
    "LTE_BANDS": r"[0-9]{1,2}(?:,[0-9]{1,2})*",
    "LTE_QUALITY_SKIP": r"0*[0-9]{1,2}(?:,0*[0-9]{1,2})*",
    "WG_ENABLED": r"[01]",
    "WG_PRIVATE_KEY": WG_KEY,
    "WG_ADDRESS": CIDR_LIST,
    "WG_PEER_PUBLIC_KEY": WG_KEY,
    "WG_ENDPOINT_HOST": r"[A-Za-z0-9.:-]+",
    "WG_ENDPOINT_PORT": r"[0-9]{1,5}",
    "WG_ALLOWED_IPS": CIDR_LIST,
    "WG_KEEPALIVE": r"[0-9]{1,3}",
    "TS_ENABLED": r"[01]",
    "TS_ADVERTISE_LAN": r"[01]",
    # a secret: an auth key only (R66, D141)
    "TS_AUTHKEY": r"tskey-auth-[A-Za-z0-9-]+",
    "TG_BOT_TOKEN": r"[0-9]{5,15}:[A-Za-z0-9_-]{30,64}",
    "TG_CHAT_ID": r"-?[0-9]{1,20}",
    # in the currency of the operator preset (SPEC R47b)
    "LOW_BALANCE": r"[0-9]{1,4}(?:\.[0-9]{1,2})?",
    # the code of a dictionary of the image (SPEC R91c); render() checks it against the files
    "BOT_LANG": r"[a-z][a-z0-9_-]{0,15}",
    # starts every SMS reply (SPEC R48); it begins with a letter or digit because the reply is the
    # text argument of sms_tool, which would take a leading "-" for an option
    "ROUTER_NAME": r"[A-Za-z0-9][A-Za-z0-9 -]{0,19}",
    # remote SIM control by SMS (SPEC R132a): 1 turns on forward, sms and ussd for SMS_ADMINS
    "SMS_REMOTE_SIM": r"[01]",
    # a secret: https only, and no quote, backslash, space or other character a shell could take
    # (the value lands inside single quotes of zz-lw-config)
    "HC_PING_URL": r"https://[A-Za-z0-9._~:/?&=%+-]{4,300}",
    # private data: comma list of numbers, each with an optional + and 6 to 15 digits, no spaces
    # (SPEC R46); written verbatim to uci lonewrt.notify.sms_admins
    "SMS_ADMINS": r"\+?[0-9]{6,15}(?:,\+?[0-9]{6,15})*",
    # REBOOT by SMS (SPEC R46b): minutes the SMSC time may be old, restarts per day; positive
    # integers of up to 4 digits, written to uci lonewrt.notify.sms_reboot_max_age / _max_day
    "SMS_REBOOT_MAX_AGE_MIN": r"[1-9][0-9]{0,3}",
    "SMS_REBOOT_MAX_PER_DAY": r"[1-9][0-9]{0,3}",
    # seconds until watchcat restarts wwan (SPEC R14a); the range is in RANGES
    "LINK_RESTART_AFTER_S": r"[1-9][0-9]{0,3}",
    # the file name of the profile's operator preset (SPEC R47d): the first 5 digits of an IMSI.
    # The other OP_ keys are judged by the router's reader, see check_preset
    "OP_MCCMNC": r"[0-9]{5}",
}
# Inclusive range of a numeric key, checked after FORMATS. LINK_RESTART_AFTER_S (SPEC R14a, D79):
# the lower bound is two ping periods of the watchcat entry (60 s), the upper bound keeps the
# interface restart ahead of the first router restart of wwan-recover (6 cycles of 5 min), also
# for a failure already there at boot.
RANGES = {
    "LINK_RESTART_AFTER_S": (120, 900),
    "WIFI_BAND_STEERING_MIN_DBM": (-85, -40),
    "WIFI_ROAM_START_DBM": (-85, -40),
    "WIFI_ROAM_DIFF_DB": (3, 20),
    "WIFI_STEER_AGGRESSIVENESS": (0, 4),
}
# Keys that take one of a few words (SPEC R3, R29c); an exact match, so DEBUG is refused.
# BOT_THEME: the bot's presence pictures, light or dark (SPEC R86c, R91c, D327)
CHOICES = {
    "WIFI_STEERING": ("0", "1"),
    "WIFI_BAND_STEERING": ("0", "1"),
    "LTE_QUALITY": ("off", "observe", "auto"),
    "LOG_LEVEL": ("info", "debug"),
    "PRESENCE": ("on", "off"),
    "BOT_THEME": ("light", "dark"),
}
# The dictionaries of the bot, one <code>.txt each (SPEC R91a)
LANG_DIR = "files/usr/share/lw/lang"
LINE = re.compile(r"([A-Z][A-Z0-9_]*)='([^']*)'")
PLACEHOLDER = re.compile(r"@([A-Z][A-Z0-9_]*)@")
# SPEC R3b: the release version, MAJOR.MINOR.PATCH with an optional -prerelease (no leading zeros in
# the numbers); ASCII only, one line
VERSION_FORMAT = re.compile(
    r"(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z-]+(\.[0-9A-Za-z-]+)*)?"
)
KEY_FILES = ("dropbear_ed25519_host_key", "dropbear_rsa_host_key")
SSH_KEY_TYPES = ("ssh-ed25519", "ssh-rsa", "ecdsa-sha2-nistp256")
# A comment is printable text (a control character would break the line of authorized_keys)
SSH_COMMENT = re.compile(r"[^\x00-\x1f\x7f]*")
# Script locations whose files may lack a shebang because they are sourced
SOURCED_DIRS = ("etc/uci-defaults/", "etc/hotplug.d/", "usr/lib/lw/")
PASSWORD_ALPHABET = "abcdefghijkmnpqrstuvwxyz23456789"  # gitleaks:allow (an alphabet, not a key)
# The data block of configurator/index.html, whose "zones" table (LuCI's, R56f) fills an empty
# TIMEZONE (R3c)
PAGE_DATA = re.compile(r'<script type="application/json" id="lw-data">(.*?)</script>', re.DOTALL)


class RenderError(Exception):
    """A problem the owner must fix in the profile, the card or the sources."""


def parse_profile(path: Path) -> dict[str, str]:
    if not path.is_file():
        raise RenderError(f"profile {path} does not exist")
    values: dict[str, str] = {}
    for number, raw in enumerate(path.read_text(encoding="utf-8").splitlines(), 1):
        line = raw.strip()
        if not line or line.startswith("#"):
            continue
        match = LINE.fullmatch(line)
        if not match:
            raise RenderError(
                f"{path.name} line {number}: expected KEY='value' with no ' inside the value"
            )
        key, value = match.groups()
        if key in values:
            raise RenderError(f"{path.name} line {number}: key {key} appears twice")
        values[key] = value
    return values


def allowed_hint(key: str) -> str:
    """What a stopped build tells the owner about the values a key takes."""
    if key in RANGES:
        return f"; use a whole number from {RANGES[key][0]} to {RANGES[key][1]}"
    if key in CHOICES:
        return f"; use {' or '.join(CHOICES[key])}"
    return ""


def check_value(key: str, value: str, name: str) -> None:
    if not value and key not in MAY_BE_EMPTY:
        # a key with a fixed list of values names it also when it is empty
        hint = allowed_hint(key) if key in CHOICES else ""
        raise RenderError(f"profile {name}: key {key} is empty{hint}")
    if key == "TS_AUTHKEY" and value.startswith(TS_REFUSED_KEY_PREFIXES):
        raise RenderError(
            f"profile {name}: key TS_AUTHKEY has an invalid value; an API token or an OAuth "
            "client secret is not supported, use an auth key that starts with tskey-auth-"
        )
    pattern = FORMATS.get(key)
    valid = not (value and pattern) or re.fullmatch(pattern, value) is not None
    if valid and value and key in RANGES:
        valid = RANGES[key][0] <= int(value) <= RANGES[key][1]
    if valid and value and key in CHOICES:
        valid = value in CHOICES[key]
    if not valid:
        raise RenderError(f"profile {name}: key {key} has an invalid value{allowed_hint(key)}")


def parse_ssh_entry(entry: str) -> tuple[str, str, str] | None:
    """One entry of SSH_KEYS as (type, base64 data, comment), None when it is malformed (R61).

    Whitespace around the entry and between its fields is dropped, so the line written to the image
    always has single spaces. The data must be strict base64 whose first field, in the SSH wire
    format a 4-byte length and the type name, is the declared type: that catches a swapped type
    and a pasted fragment without parsing the rest of the key.
    """
    fields = entry.split(None, 2)
    if len(fields) < 2 or fields[0] not in SSH_KEY_TYPES:
        return None
    key_type, data = fields[0], fields[1]
    comment = fields[2].strip() if len(fields) == 3 else ""
    # no ';' to test for: the entry is what is left between two of them
    if not SSH_COMMENT.fullmatch(comment):
        return None
    try:
        blob = base64.b64decode(data, validate=True)
        (length,) = struct.unpack(">I", blob[:4])
    except (ValueError, struct.error):  # binascii.Error is a ValueError; so is non-ASCII data
        return None
    # what validate=True lets through differs between Python versions (3.12 drops excess '='), so
    # only the canonical spelling of the bytes counts
    if base64.b64encode(blob).decode() != data:
        return None
    if blob[4 : 4 + length] != key_type.encode():
        return None
    return key_type, data, comment


def parse_ssh_keys(value: str, name: str) -> list[tuple[str, str, str]]:
    """The keys of SSH_KEYS in order, each key (type and data, not the comment) once (R61, D114).

    An empty entry, such as `a;;b`, a leading or a trailing `;`, is malformed like any other bad
    entry: it is most likely a pasted key that lost its text. The error gives the entry's number
    (1-based) and never the entry.
    """
    keys: list[tuple[str, str, str]] = []
    if not value:
        return keys
    for number, entry in enumerate(value.split(";"), 1):
        key = parse_ssh_entry(entry)
        if key is None:
            raise RenderError(
                f"profile {name}: key SSH_KEYS entry {number} is malformed; "
                f"expected <type> <base64 data> [comment], type {', '.join(SSH_KEY_TYPES)}"
            )
        if all(key[:2] != seen[:2] for seen in keys):
            keys.append(key)
    return keys


def check_tailscale_keys(values: dict[str, str], name: str) -> None:
    """R63f, D150: Tailscale keys with TS_ENABLED='0' stop the build, naming each key that is set."""
    if values["TS_ENABLED"] == "1":
        return
    for key, is_set in (
        ("TS_AUTHKEY", bool(values["TS_AUTHKEY"])),
        ("TS_ADVERTISE_LAN", values["TS_ADVERTISE_LAN"] == "1"),
    ):
        if is_set:
            raise RenderError(f"profile {name}: key {key} is set but TS_ENABLED is 0")


def lan_prefix(lan_ip: str) -> str:
    """The network address of the LAN as the router configures it, a /24 (R67):
    192.168.5.0/24 for 192.168.5.1. The octets go through int, so 192.168.05.1 reads as 5."""
    first, second, third, _ = (int(octet) for octet in lan_ip.split("."))
    return f"{first}.{second}.{third}.0/24"


def tailscale_warnings(values: dict[str, str]) -> list[str]:
    """R67b, D142: a route into a LAN that many homes share is a warning, never a stop."""
    if values["TS_ADVERTISE_LAN"] != "1" or values["TS_LAN_PREFIX"] not in TS_COMMON_LAN_PREFIXES:
        return []
    return [
        (
            f"warning: TS_ADVERTISE_LAN is 1 and LAN_IP is in {values['TS_LAN_PREFIX']}, the network "
            "of many homes: a device at home on the same network cannot tell it from the router's "
            "LAN; set LAN_IP to another network"
        )
    ]


REMOTE_SIM_WORDS = ("forward", "sms", "ussd", "data")


def check_remote_sim_name(values: dict[str, str], name: str) -> None:
    """R132k, D473: with remote SIM control on, a ROUTER_NAME whose first word is a command word makes
    the router's own replies look like a command of another router; the error names both keys and
    never the name."""
    first = values["ROUTER_NAME"].split(" ", 1)[0].lower()
    if values["SMS_REMOTE_SIM"] == "1" and first in REMOTE_SIM_WORDS:
        raise RenderError(
            f"profile {name}: key ROUTER_NAME starts with forward, sms, ussd or data, which SMS_REMOTE_SIM "
            "1 does not allow: another router would take its replies for a command; use another name"
        )


def remote_sim_warnings(values: dict[str, str], missing: set[str]) -> list[str]:
    """R132a, R132i: a profile without SMS_REMOTE_SIM builds as with 0, and remote SIM control with no
    admin number can never run; both are warnings that name the key, never a stop."""
    warnings = []
    if "SMS_REMOTE_SIM" in missing:
        warnings.append(
            "warning: key SMS_REMOTE_SIM is missing from the profile and is built as 0 (remote SIM "
            "control off); add the line SMS_REMOTE_SIM='0' or '1'"
        )
    if values["SMS_REMOTE_SIM"] == "1" and not values["SMS_ADMINS"]:
        warnings.append(
            "warning: SMS_REMOTE_SIM is 1 and SMS_ADMINS is empty: remote SIM control needs an "
            "admin number and does nothing without one"
        )
    return warnings


def check_bot_lang(values: dict[str, str], lang_dir: Path, name: str) -> None:
    """BOT_LANG is the code of a dictionary the image ships (SPEC R3, R91c); the error names the
    key and the codes, never the value."""
    codes = sorted(path.stem for path in lang_dir.glob("*.txt"))
    if values["BOT_LANG"] not in codes:
        raise RenderError(
            f"profile {name}: key BOT_LANG has an invalid value; use one of: {', '.join(codes)}"
        )


def check_lte_quality(values: dict[str, str], name: str) -> None:
    bands = {int(band) for band in values["LTE_BANDS"].split(",") if band}
    skip = {int(band.lstrip("0") or "0")
            for band in values["LTE_QUALITY_SKIP"].split(",") if band}
    if not skip <= bands or any(not 1 <= band <= 64 for band in skip):
        raise RenderError(
            f"profile {name}: key LTE_QUALITY_SKIP must list bands 1–64 in LTE_BANDS"
        )
    if values["LTE_QUALITY"] == "auto":
        if not skip:
            raise RenderError(f"profile {name}: key LTE_QUALITY_SKIP is required for auto")
        if len(bands) < 2 or not bands <= set(range(1, 65)):
            raise RenderError(
                f"profile {name}: key LTE_QUALITY auto needs two distinct LTE_BANDS in 1–64"
            )


def validate(values: dict[str, str], required: list[str], name: str) -> None:
    for key in values:
        if key not in required:
            raise RenderError(f"profile {name}: unknown key {key} (not in generic.conf)")
    for key in required:
        if key not in values:
            # a profile older than a new key fails here (R3); say how to bring it up to date
            fix = f"add the line {key}=''" if key in MAY_BE_EMPTY else "copy it from generic.conf"
            raise RenderError(f"profile {name}: key {key} is missing; {fix}")
        check_value(key, values[key], name)
    parse_ssh_keys(values["SSH_KEYS"], name)
    if values["ROOT_PASSWORD"] and values["ROOT_PASSWORD_HASH"]:
        raise RenderError(
            f"profile {name}: keys ROOT_PASSWORD and ROOT_PASSWORD_HASH are both set; use one"
        )
    if values["WG_ENABLED"] == "1":
        for key in REQUIRED_WHEN_WG_ENABLED:
            if not values[key]:
                raise RenderError(f"profile {name}: key {key} is empty but WG_ENABLED is 1")
    check_lte_quality(values, name)
    check_tailscale_keys(values, name)
    check_remote_sim_name(values, name)
    preset = [PRESET_FILE_KEY, *(key for key, _ in PRESET_KEYS)]
    if any(values[key] for key in preset):
        for key in preset:
            if not values[key] and key != PRESET_OPTIONAL:
                raise RenderError(
                    f"profile {name}: key {key} is empty but another OP_ key is set; set all of "
                    f"them ({PRESET_OPTIONAL} may stay empty) or none"
                )


def preset_text(values: dict[str, str]) -> str | None:
    """The preset file of the profile's OP_ keys (R47d); None when the profile carries none."""
    if not values[PRESET_FILE_KEY]:
        return None
    return "".join(f"{file_key}='{values[key]}'\n" for key, file_key in PRESET_KEYS if values[key])


def check_preset(values: dict[str, str], reader: Path, shell: list[str], name: str) -> None:
    """Stop the build when the router would reject the profile's preset (R47d).

    The image's own reader (operators.sh) judges the file, run by the shell of the sh -n check, so
    the build and the router cannot come to disagree about a rule. The reader takes the file as
    data and its answer names a line or a key of the file, never a value; the error names the
    profile key.
    """
    lines = [key for key, _ in PRESET_KEYS if values[key]]
    by_file_key = {file_key: key for key, file_key in PRESET_KEYS}
    with tempfile.TemporaryDirectory() as scratch:
        file = Path(scratch) / "preset"
        file.write_text(preset_text(values) or "", encoding="utf-8")
        result = subprocess.run(
            [*shell, "-c", PRESET_CHECK, "sh", str(reader), str(file)],
            capture_output=True,
            text=True,
            check=False,
        )
    if result.returncode == 0:
        return
    if result.returncode != 1:
        raise RenderError(f"the preset reader {reader} did not run: {result.stderr.strip()}")
    answer = result.stdout.strip()
    if answer == "pattern":
        raise RenderError(
            f"profile {name}: key OP_BALANCE_REPLY_PATTERN has an invalid value; see "
            '"The reply pattern" in docs/operators.md'
        )
    by_key = re.fullmatch(r"read line [0-9]+: unknown key or bad value for ([A-Z_]+)", answer)
    by_line = re.match(r"read line ([0-9]+):", answer)
    if by_key and by_key.group(1) in by_file_key:
        key = by_file_key[by_key.group(1)]
    elif by_line and 0 < int(by_line.group(1)) <= len(lines):
        key = lines[int(by_line.group(1)) - 1]
    else:
        raise RenderError(f"profile {name}: the OP_ keys make no valid operator preset")
    raise RenderError(
        f'profile {name}: key {key} has an invalid value; see "File format" in docs/operators.md'
    )


def read_zones(page: Path | None) -> dict[str, str]:
    if page is None or not page.is_file():
        raise RenderError(f"no zone list: the configurator page {page} is missing")
    match = PAGE_DATA.search(page.read_text(encoding="utf-8"))
    zones = json.loads(match.group(1)).get("zones") if match else None
    if not isinstance(zones, dict) or not zones:
        raise RenderError(f"no zone list in {page}")
    return zones


def fill_timezone(values: dict[str, str], page: Path | None, name: str) -> bool:
    """An empty TIMEZONE takes the string of ZONENAME from the configurator's table (R3c, D127).

    The page is read only then, so a profile with its own TIMEZONE builds without it. True when
    the string came from the table.
    """
    if values["TIMEZONE"]:
        return False
    zones = read_zones(page)
    if values["ZONENAME"] not in zones:
        raise RenderError(
            f"profile {name}: key TIMEZONE is empty and ZONENAME is not in the configurator's "
            "list of time zones; set TIMEZONE"
        )
    values["TIMEZONE"] = zones[values["ZONENAME"]]
    return True


def notify_state(values: dict[str, str]) -> str:
    """Notifications need both the token and the chat; with only one of them the image runs as
    without them and logs that once at first boot (SPEC R38a)."""
    token, chat = (values[key] for key in NOTIFY_KEYS)
    if token and chat:
        return "on"
    if token or chat:
        return "off (only one of TG_BOT_TOKEN and TG_CHAT_ID is set)"
    return "off"


def add_balance_cron(out: Path, values: dict[str, str]) -> bool:
    """Append the weekly balance job when the profile turns it on (SPEC R35, R36); the generic image
    keeps the crontab of the sources (SPEC R7 table)."""
    if not (values["TG_BOT_TOKEN"] and values["TG_CHAT_ID"] and values["LOW_BALANCE"]):
        return False
    crontab = out / "etc/crontabs/root"
    text = crontab.read_text(encoding="ascii")
    if not text.endswith("\n"):
        text += "\n"
    crontab.write_text(text + BALANCE_CRON + "\n", encoding="ascii")
    return True


def add_heartbeat_cron(out: Path, values: dict[str, str]) -> bool:
    """Append the heartbeat job when the profile has a ping address (SPEC R42); it does not depend
    on the notification keys."""
    if not values["HC_PING_URL"]:
        return False
    crontab = out / "etc/crontabs/root"
    text = crontab.read_text(encoding="ascii")
    if not text.endswith("\n"):
        text += "\n"
    crontab.write_text(text + HEARTBEAT_CRON + "\n", encoding="ascii")
    return True


def add_tailscale(out: Path, src: Path, values: dict[str, str]) -> bool:
    """Add what only a tailscale image has (R63, R64b): the tree src/files-tailscale and, with an
    auth key in the profile, its file. Nothing at all when TS_ENABLED is 0."""
    if values["TS_ENABLED"] != "1":
        return False
    shutil.copytree(src / TS_TREE, out, dirs_exist_ok=True)
    if values["TS_AUTHKEY"]:
        key = out / TS_KEY_REL
        key.parent.mkdir(parents=True, exist_ok=True)
        key.write_text(values["TS_AUTHKEY"] + "\n", encoding="ascii")
    return True


def read_card(path: Path | None) -> dict[str, str]:
    if path is None or not path.is_file():
        return {}
    card: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        key, sep, value = line.partition("=")
        if sep and key in ("ssid", "wifi", "root") and key not in card:
            card[key] = value
    if card.get("wifi") and not re.fullmatch(PASSWORD, card["wifi"]):
        raise RenderError(f"card {path}: wifi= must be 8-63 printable ASCII characters")
    # a cut or edited card would otherwise give the router a root password like "x"
    if card.get("root") and not re.fullmatch(PASSWORD, card["root"]):
        raise RenderError(f"card {path}: root= must be 8-63 printable ASCII characters")
    return card


def draw_password() -> str:
    groups = ("".join(secrets.choice(PASSWORD_ALPHABET) for _ in range(4)) for _ in range(3))
    return "-".join(groups)


def hash_password(password: str) -> str:
    result = subprocess.run(
        ["openssl", "passwd", "-6", "-stdin"],
        input=password + "\n",
        capture_output=True,
        text=True,
        check=False,
    )
    digest = result.stdout.strip()
    if result.returncode != 0 or not digest.startswith("$6$"):
        raise RenderError(f"openssl passwd -6 failed: {result.stderr.strip()}")
    return digest


def resolve_passwords(values: dict[str, str], card_in: Path | None) -> tuple[str, dict] | None:
    """Fill empty WIFI_KEY and the root hash; return (card text, origin) when a card applies.

    A ROOT_PASSWORD from the profile is hashed here (D73). A card is written when a password is
    drawn, and whenever a card for the profile already exists: then it is rewritten from what the
    image holds (R33b), so it never names a password the image does not have. Drawn values come
    from the old card; a value the profile sets replaces the card's. With only a root hash there
    is no clear root password and the card says so. A hash gets a new salt on every build, as for
    a drawn password: the password stays, the hash not.
    """
    need_wifi = not values["WIFI_KEY"]
    own_root = values["ROOT_PASSWORD"]
    need_root = not own_root and not values["ROOT_PASSWORD_HASH"]
    has_card = card_in is not None and card_in.is_file()
    if own_root:
        values["ROOT_PASSWORD_HASH"] = hash_password(own_root)
    if not (need_wifi or need_root or has_card):
        return None
    old = read_card(card_in)
    origin = {}
    card = {"ssid": values["WIFI_SSID"], "wifi": values["WIFI_KEY"]}
    if need_wifi:
        card["wifi"] = old.get("wifi") or draw_password()
        values["WIFI_KEY"] = card["wifi"]
        origin["wifi"] = "reused from card" if old.get("wifi") else "drawn"
    if own_root:
        card["root"] = own_root
        origin["root"] = "from profile"
    elif need_root:
        card["root"] = old.get("root") or draw_password()
        values["ROOT_PASSWORD_HASH"] = hash_password(card["root"])
        origin["root"] = "reused from card" if old.get("root") else "drawn"
    return card_text(card, values), origin


def card_text(card: dict[str, str], values: dict[str, str]) -> str:
    lines = [f"{key}={card[key]}" for key in ("ssid", "wifi", "root") if key in card]
    lan = values["LAN_IP"]
    country = values["WIFI_COUNTRY"]
    root = (
        "password from the root= line"
        if "root" in card
        else "password behind ROOT_PASSWORD_HASH in the profile (it is not on this card)"
    )
    hints = f"""
LTE router with OpenWrt (ZTE MF289F): passwords and hints

- WiFi: the network name is ssid=, the password is wifi= (the same network on 2.4 and 5 GHz).
- Router panel (LuCI): https://{lan}, user root, {root}.
  The browser warns that the certificate is not trusted. The router signs it itself, so this is expected:
  choose Advanced and continue.
- A reset with the button restores the settings from the image, including the passwords on this card.
- SIM card with a PIN: remove the PIN in a phone, or put it into the profile (WWAN_PIN) and build again.
  A PIN entered in LuCI (Network > Interfaces > WWAN > Edit > PIN) is lost at a reset with the button.
- No internet 5 minutes after boot: enter the operator's APN in LuCI:
  Network > Interfaces > WWAN > Edit > APN, then Save & Apply.
- The router works on LTE and sets LTE again at every boot. Only when LTE stays dead after a restart
  does it switch to 2G (EDGE) for a while. A network mode set in LuCI lasts until the next boot.
- When the internet fails, the router first restarts the connection by itself, then, if that does not help, the whole router.
  To turn off the router restarts in LuCI: System > Scheduled Tasks, delete the line with /usr/sbin/wwan-recover.
- SMS: when the modem holds more than 30 messages, the router saves all of them to
  /root/sms-archive/ every day at 04:10 and deletes the oldest, keeping 20.
- To change the WiFi country (now {country}) in LuCI: Network > Wireless > Edit on each radio >
  Advanced Settings > Country Code.
- SSH warns that the host key changed: expected after a flash or a reset with the button, when
  the router makes a new key. Run ssh-keygen -R {lan} and connect again.
"""
    return "\n".join(lines) + "\n" + hints


def read_version(path: Path) -> str:
    """The version of the VERSION file; a missing file or a bad value stops the build (R3b)."""
    if not path.is_file():
        raise RenderError(f"VERSION is missing: {path} must hold the release, for example 0.1.0")
    version = path.read_bytes().decode("utf-8", errors="replace").removesuffix("\n")
    if not VERSION_FORMAT.fullmatch(version):
        shown = version[:40].replace("\n", "\\n")
        raise RenderError(
            f"VERSION is not MAJOR.MINOR.PATCH with an optional -prerelease, for example 0.1.0 "
            f"or 0.2.0-rc.1: got '{shown}' in {path}"
        )
    return version


def src_digest(src: Path) -> str:
    """sha256 over `relative path NUL sha256(content) LF` for every file under src, sorted.

    Sorted as strings, not as paths: `files-tailscale/x` comes before `files/x` as text and after
    it as path parts, and the digest is meant to be reproducible with `sort` (R7b)."""
    outer = hashlib.sha256()
    rels = sorted(p.relative_to(src).as_posix() for p in src.rglob("*") if p.is_file())
    for rel in rels:
        path = src / rel
        inner = hashlib.sha256(path.read_bytes()).hexdigest()
        outer.update(f"{rel}\0{inner}\n".encode())
    return outer.hexdigest()


def fill_placeholders(out: Path, values: dict[str, str]) -> None:
    for path in sorted(p for p in out.rglob("*") if p.is_file()):
        text = path.read_bytes().decode("utf-8", errors="surrogateescape")
        if not PLACEHOLDER.search(text):
            continue

        def replace(match: re.Match, rel: str = path.relative_to(out).as_posix()) -> str:
            key = match.group(1)
            if key not in values:
                raise RenderError(f"{rel}: placeholder @{key}@ is not a profile key")
            return values[key]

        filled = PLACEHOLDER.sub(replace, text)
        path.write_bytes(filled.encode("utf-8", errors="surrogateescape"))


def folder_key_ids(line: str) -> set[tuple[str, str]]:
    """The (type, data) pairs a line of profiles/<name>/authorized_keys holds; none for a comment or
    a blank line. The line may start with options (`from="..." ssh-ed25519 ...`), so a type is
    searched for as a word; the folder file is the owner's and R61 does not validate it."""
    if line.lstrip().startswith("#"):
        return set()
    return set(re.findall(rf"(?:^|\s)({'|'.join(SSH_KEY_TYPES)})\s+(\S+)", line))


def write_authorized_keys(
    profile_dir: Path, out: Path, ssh_keys: list[tuple[str, str, str]]
) -> bool:
    """Write /etc/dropbear/authorized_keys: the keys of SSH_KEYS, then the lines of the profile
    folder's file whose key is not among them (R61, D114). The same key is the same type and data,
    whatever the comment or options. Folder lines are copied as they are and are not compared
    with each other; with an empty SSH_KEYS the file is copied unchanged, as before R61. With
    neither source there is no file."""
    source = profile_dir / "authorized_keys"
    if not ssh_keys and not source.is_file():
        return False
    target = out / "etc/dropbear/authorized_keys"
    target.parent.mkdir(parents=True, exist_ok=True)
    if not ssh_keys:
        shutil.copyfile(source, target)
        return True
    seen = {key[:2] for key in ssh_keys}
    lines = [" ".join(part for part in key if part) for key in ssh_keys]
    if source.is_file():
        text = source.read_text(encoding="utf-8", errors="surrogateescape")
        lines += [
            line for line in text.removesuffix("\n").split("\n") if not folder_key_ids(line) & seen
        ]
    target.write_text("\n".join(lines) + "\n", encoding="utf-8", errors="surrogateescape")
    return True


def install_key_files(
    profile_dir: Path, out: Path, ssh_keys: list[tuple[str, str, str]]
) -> list[str]:
    installed = ["authorized_keys"] if write_authorized_keys(profile_dir, out, ssh_keys) else []
    for name in KEY_FILES:
        source = profile_dir / name
        if source.is_file():
            target = out / "etc/dropbear" / name
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(source, target)
            installed.append(name)
    if installed:
        (out / "etc/dropbear").chmod(0o700)
    return installed


def has_shebang(path: Path) -> bool:
    with path.open("rb") as handle:
        return handle.read(2) == b"#!"


def is_script(rel: str, path: Path) -> bool:
    if has_shebang(path):
        with path.open("rb") as handle:
            return b"sh" in handle.readline()
    return rel.startswith(SOURCED_DIRS)


def set_dir_modes(out: Path) -> None:
    # ImageBuilder copies FILES with `cp -p`, so these modes land on /, /etc, /usr/sbin ... of the
    # image; a checkout under umask 002 would make them group-writable.
    private = (
        out / "etc/dropbear",
        out / "etc/lw-wifi-backup",
        out / TS_KEY_REL.rpartition("/")[0],
    )
    for path in [out, *(p for p in out.rglob("*") if p.is_dir())]:
        path.chmod(0o700 if path in private else 0o755)


def set_modes(out: Path) -> list[str]:
    """Set image file modes; return the shell scripts (relative paths) for the syntax check."""
    set_dir_modes(out)
    scripts = []
    for path in sorted(p for p in out.rglob("*") if p.is_file()):
        rel = path.relative_to(out).as_posix()
        if rel.startswith("etc/dropbear/") or rel in ("etc/crontabs/root", TS_KEY_REL):
            path.chmod(0o600)
        elif rel.startswith("etc/uci-defaults/"):
            # D15: first boot deletes it only from the writable layer; the copy in the read-only
            # image keeps the secrets for whoever holds the image or the router
            path.chmod(0o700)
        elif has_shebang(path):
            path.chmod(0o755)  # executables, e.g. /usr/lib/lw/lw-apn run by the hotplug
        else:
            path.chmod(0o644)  # sourced helpers such as /usr/lib/lw/common.sh, configs
        if is_script(rel, path):
            scripts.append(rel)
    return scripts


def syntax_check(out: Path, scripts: list[str], shell: list[str]) -> None:
    for rel in scripts:
        result = subprocess.run(
            [*shell, "-n", str(out / rel)], capture_output=True, text=True, check=False
        )
        if result.returncode != 0:
            message = result.stderr.strip().replace(str(out) + "/", "")
            raise RenderError(f"syntax error in {rel}: {message}")


def shell_command(rootfs: Path | None) -> list[str]:
    """busybox ash of the OpenWrt rootfs (same parser as the router), else the host's busybox."""
    if rootfs and (rootfs / "bin/busybox").is_file():
        libs = f"{rootfs}/lib:{rootfs}/usr/lib"
        loader = str(rootfs / "lib/ld-musl-x86_64.so.1")
        return [loader, "--library-path", libs, str(rootfs / "bin/busybox"), "sh"]
    host = shutil.which("busybox")
    if host:
        return [host, "sh"]
    raise RenderError("no busybox for sh -n: run ./fetch-deps.sh rootfs or install busybox")


def render(args: argparse.Namespace) -> None:
    template = parse_profile(args.profiles / "generic.conf")
    values = parse_profile(args.profiles / f"{args.name}.conf")
    missing = {key for key in template.keys() & DEFAULT_IF_MISSING if key not in values}
    for key in template.keys() & DEFAULT_IF_MISSING:
        values.setdefault(key, template[key])
    validate(values, list(template), args.name)
    check_bot_lang(values, args.src / LANG_DIR, args.name)
    values["TS_LAN_PREFIX"] = lan_prefix(values["LAN_IP"])
    zone_filled = fill_timezone(values, args.zones, args.name)
    version = read_version(args.version_file)
    shell = shell_command(args.rootfs)
    preset = preset_text(values)
    if preset is not None:
        check_preset(values, args.src / "files/usr/lib/lw/operators.sh", shell, args.name)
    card = resolve_passwords(values, args.card_in)

    out: Path = args.out
    if out.exists() and any(out.iterdir()):
        raise RenderError(f"output directory {out} is not empty")
    shutil.copytree(args.src / "files", out, dirs_exist_ok=True)
    tailscale = add_tailscale(out, args.src, values)
    fill_placeholders(out, values)
    if preset is not None:
        # R47d: also in place of a preset of the image with the same name
        (out / PRESET_DIR / values[PRESET_FILE_KEY]).write_text(preset, encoding="utf-8")
    balance = add_balance_cron(out, values)
    heartbeat = add_heartbeat_cron(out, values)
    ssh_keys = parse_ssh_keys(values["SSH_KEYS"], args.name)
    keys = install_key_files(args.profiles / args.name, out, ssh_keys)
    built = datetime.now(UTC).strftime("%Y-%m-%dT%H:%M:%SZ")
    digest = src_digest(args.src)
    build_id = f"version={version}\nprofile={args.name}\nbuilt={built}\nsrc_sha256={digest}\n"
    (out / "etc/lw-build").write_text(build_id, encoding="ascii")
    (out / "etc/lw-wifi-backup").mkdir(exist_ok=True)
    scripts = set_modes(out)
    syntax_check(out, scripts, shell)

    notes = [
        f"profile {args.name}, version {version}, src_sha256 {digest[:12]}",
        f"{len(scripts)} scripts pass sh -n ({shell[-2]})",
        f"SSH key files from profile: {', '.join(keys) or 'none'}",
        f"SSH_KEYS: {len(ssh_keys)} keys",
        f"notifications: {notify_state(values)}" + (", weekly balance check" if balance else ""),
        f"heartbeat: {'on' if heartbeat else 'off'}",
        f"TIMEZONE: {'from ZONENAME' if zone_filled else 'from the profile'}",
        f"operator preset: {'from the profile' if preset is not None else 'only those of the image'}",
        f"tailscale: {'in the image' if tailscale else 'not in the image'}",
        *tailscale_warnings(values),
        *remote_sim_warnings(values, missing),
    ]
    if card and args.card_out:
        args.card_out.write_text(card[0], encoding="utf-8")
        args.card_out.chmod(0o600)
        notes.append("passwords: " + ", ".join(f"{k} {how}" for k, how in card[1].items()))
    for note in notes:
        print(f"render: {note}", file=sys.stderr)


def main() -> int:
    parser = argparse.ArgumentParser(description="Render the rootfs overlay for one build profile.")
    parser.add_argument("--name", required=True)
    parser.add_argument("--profiles", type=Path, required=True)
    parser.add_argument("--src", type=Path, required=True)
    parser.add_argument("--version-file", type=Path, required=True, help="the VERSION file")
    parser.add_argument("--out", type=Path, required=True)
    parser.add_argument("--card-in", type=Path, help="existing password card to reuse")
    parser.add_argument("--card-out", type=Path, help="where to write the password card")
    parser.add_argument("--rootfs", type=Path, help="OpenWrt rootfs whose busybox checks syntax")
    parser.add_argument("--zones", type=Path, help="configurator page whose zones fill TIMEZONE")
    args = parser.parse_args()
    try:
        render(args)
    except RenderError as error:
        print(f"render: error: {error}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
