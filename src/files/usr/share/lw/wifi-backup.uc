// R118a/R118c: SSIDs containing NUL are unsupported because iwinfo cannot carry them.
import * as fs from 'fs';
import { cursor } from 'uci';

const dir = '/etc/lw-wifi-backup';
const db = dir + '/networks.json';
const run = '/var/run/lw-wifi-backup/';
const staged = db + '.new';
const marker = run + 'remove-requested';
const security_types = ['open', 'psk', 'sae', 'psk-sae'];
const outcomes = [
    'In use', 'Trying now', 'Worked last time', 'Not tried yet', 'Not in range',
    'Too weak', 'Wrong password', 'Could not connect', 'Same address range as this router',
    'No internet', 'Needs a sign-in page', 'Test passed'
];

function failure(word) {
    return { ok: false, error: word };
}

function parse(text) {
    try {
        return text ? json(text) : null;
    } catch (error) {
        return null;
    }
}

function valid_hex(text) {
    // The regex engine stops at NUL; validate the ASCII bytes through their hex encoding.
    return length(text) % 2 == 0 && match(hexenc(text), /^(3[0-9]|6[1-6])*$/);
}

function name_error(id) {
    if (type(id) != 'string')
        return 'invalid-name';
    if (!length(id))
        return 'empty-name';
    if (length(id) > 64)
        return 'long-name';
    if (!valid_hex(id) || match(id, /^([0-9a-f]{2})*00/))
        return 'invalid-name';
}

function password_error(security, password) {
    if (security == 'open' && password === '')
        return;
    if (type(password) != 'string' || length(password) < 8 || length(password) > 63)
        return 'password-length';
    if (!match(hexenc(password), /^([2-6][0-9a-f]|7[0-9a-e])+$/))
        return 'password-characters';
}

function security_error(security) {
    switch (security) {
    case 'enterprise': return 'enterprise';
    case 'wep':
    case 'tkip': return 'legacy-security';
    default: return 'unsupported-security';
    }
}

function load_list() {
    const raw = fs.readfile(db, 4096);
    if (raw == null) {
        const files = fs.lsdir(dir);
        if (files != null)
            return 'networks.json' in files ? null : [];
        const etc = fs.lsdir('/etc');
        return etc != null && !('lw-wifi-backup' in etc) ? [] : null;
    }
    if (length(raw) == 4096)
        return null;
    const list = parse(raw);
    if (type(list) != 'array' || length(list) > 5)
        return null;
    const seen = {};
    for (let entry in list) {
        if (type(entry) != 'object' || type(entry.ssid_hex) != 'string' ||
            name_error(entry.ssid_hex) || seen[entry.ssid_hex] ||
            !(entry.security in security_types) || type(entry.password) != 'string' ||
            password_error(entry.security, entry.password) ||
            (entry.security == 'open' && entry.password != ''))
            return null;
        seen[entry.ssid_hex] = true;
    }
    return list;
}

function runtime() {
    const state = parse(fs.readfile(run + 'outcomes.json', 4096));
    return type(state) == 'object' ? state : {};
}

function display_name(id) {
    // R118: exact identity is always hex. Keep non-UTF-8 out of the JSON reply.
    const ascii = '(0[1-9a-f]|[1-7][0-9a-f])';
    const trail = '[89ab][0-9a-f]';
    const two = '(c[2-9a-f]|d[0-9a-f])' + trail;
    const three = '(e0[ab][0-9a-f]|e[1-9abcef]' + trail + '|ed[89][0-9a-f])' + trail;
    const four = '(f0[9ab][0-9a-f]|f[1-3]' + trail + '|f48[0-9a-f])' + trail + trail;
    return match(id, regexp('^(' + join('|', [ascii, two, three, four]) + ')+$'))
        ? hexdec(id) : '[SSID ' + id + ']';
}

// R131: the page polls the click's outcome through `read`; nothing but the state, the result and the time leaves.
function click_state() {
    const file = parse(fs.readfile(run + 'click.json', 256));
    if (type(file) != 'object' || !(file.state in ['running', 'done']))
        return { state: 'none', result: '', at: 0 };
    return {
        state: file.state,
        result: file.result in ['in_use', 'none', 'error'] ? file.result : '',
        at: type(file.at) == 'int' && file.at > 0 ? file.at : 0
    };
}

// R131g, R131j: the page polls the outcome of a leave and of a test; nothing but their state leaves.
function job_state(name, results) {
    const file = parse(fs.readfile(run + name, 256));
    if (type(file) != 'object' || !(file.state in ['running', 'done']))
        return { state: 'none', result: '', ssid_hex: '', at: 0 };
    return {
        state: file.state,
        result: file.result in results ? file.result : '',
        ssid_hex: type(file.ssid_hex) == 'string' && !name_error(file.ssid_hex) ? file.ssid_hex : '',
        at: type(file.at) == 'int' && file.at > 0 ? file.at : 0
    };
}

// R128a, R131f: the RAM record of the network in use, written by the repair and the click's worker.
function in_use_record() {
    const record = {};
    for (let line in split(fs.readfile('/tmp/lw-link.backup', 4096) ?? '', '\n')) {
        const eq = index(line, '=');
        if (eq > 0)
            record[substr(line, 0, eq)] = substr(line, eq + 1);
    }
    const id = record.ssid;
    return type(id) == 'string' && !name_error(id) ? { id, manual: record.manual == '1' } : { id: '', manual: false };
}

function read_list(list) {
    const state = runtime();
    const record = in_use_record();
    const leaving = !!fs.lstat(run + 'withdrawing') || !!fs.lstat(run + 'back-requested');
    const networks = [];
    for (let entry in list ?? []) {
        const outcome = state.outcomes?.[entry.ssid_hex];
        push(networks, {
            name: display_name(entry.ssid_hex), ssid_hex: entry.ssid_hex,
            security: entry.security, password: entry.security == 'open' ? 'none' : 'saved',
            outcome: outcome in outcomes ? outcome : 'Not tried yet'
        });
    }
    return {
        ok: true, readable: list != null, trying: state.trying === true, click: click_state(), networks,
        active: leaving ? null : (state.active ?? null), in_use: record.id, manual: record.manual, leaving,
        back: job_state('back.json', ['ok', 'failed', 'busy']),
        test: job_state('test.json', ['passed', 'failed', 'error'])
    };
}

function cleanup() {
    let sync_needed = false;
    for (let path in [staged, marker + '.new']) {
        if (!fs.lstat(path))
            continue;
        if (!fs.unlink(path))
            return false;
        if (path == staged)
            sync_needed = true;
    }
    return !sync_needed || system(['sync']) == 0;
}

function stage(path, content) {
    const file = fs.open(path, 'wx', 0600);
    if (!file)
        return false;
    const written = file.write(content);
    const flushed = file.flush();
    const closed = file.close();
    if (written == length(content) && flushed && closed)
        return true;
    fs.unlink(path);
    return false;
}

function save(list, removed) {
    const directory = fs.stat(dir);
    if (directory ? directory.mode != 0700 && !fs.chmod(dir, 0700) : !fs.mkdir(dir, 0700))
        return failure('write-failed');

    if (!stage(staged, sprintf('%J\n', list)))
        return failure('write-failed');
    // BusyBox sync on OpenWrt flushes the staged data before publishing it.
    if (system(['sync']) != 0) {
        fs.unlink(staged);
        return failure('write-failed');
    }
    if (removed && runtime().active == removed &&
        (!stage(marker + '.new', removed + '\n') || !fs.rename(marker + '.new', marker))) {
        fs.unlink(staged);
        fs.unlink(marker + '.new');
        return failure('write-failed');
    }
    if (!fs.rename(staged, db)) {
        fs.unlink(staged);
        return failure('write-failed');
    }
    // The new list is already in place, so a failed second sync must not report a refusal (R118e).
    system(['sync']);
    return { ok: true };
}

function add(list, request, id) {
    if (length(list) >= 5)
        return failure('list-full');
    const error = name_error(id);
    if (error)
        return failure(error);
    for (let entry in list)
        if (entry.ssid_hex == id)
            return failure('duplicate-name');

    const security = request.security;
    const encoded = 'password_hex' in request ? request.password_hex : '';
    if (type(encoded) != 'string' || length(encoded) > 126)
        return failure('password-length');
    if (!valid_hex(encoded))
        return failure('password-characters');
    const password = hexdec(encoded);
    const bad_password = password_error(security, password);
    if (bad_password)
        return failure(bad_password);
    if (!(security in security_types))
        return failure(security_error(security));
    if (security == 'open' && password != '')
        return failure('unexpected-password');
    push(list, { ssid_hex: id, security, password });
    return save(list);
}

function mutate(action, list) {
    if (list == null)
        return failure('list-unreadable');
    const request = parse(fs.stdin.read('all'));
    if (type(request) != 'object' || 'name' in request || 'password' in request)
        return failure('invalid-request');
    const id = 'ssid_hex' in request ? request.ssid_hex : '';
    if (action == 'add')
        return add(list, request, id);

    const error = name_error(id);
    if (error)
        return failure(error);
    const position = index(map(list, entry => entry.ssid_hex), id);
    if (position < 0)
        return failure('not-found');
    if (action == 'remove') {
        splice(list, position, 1);
        return save(list, id);
    }
    if (!(request.direction in ['up', 'down']))
        return failure('invalid-direction');
    const next = position + (request.direction == 'up' ? -1 : 1);
    if (next < 0 || next >= length(list))
        return { ok: true };
    const entry = list[position];
    list[position] = list[next];
    list[next] = entry;
    return save(list);
}

function call(command) {
    const pipe = fs.popen(command);
    if (!pipe)
        return null;
    const answer = pipe.read('all');
    return pipe.close() == 0 ? parse(answer) : null;
}

function ap_ifname() {
    const status = call('ubus -t 3 call network.wireless status');
    for (let iface in status?.radio0?.interfaces ?? []) {
        if (iface?.config?.mode == 'ap' && type(iface.ifname) == 'string' &&
            match(iface.ifname, /^[A-Za-z0-9_.-]{1,15}$/))
            return iface.ifname;
    }
}

function scan_security(encryption) {
    if (encryption?.enabled === false)
        return 'open';
    const auth = map(encryption?.authentication ?? [], value => lc(value));
    const versions = encryption?.wpa ?? [];
    const ciphers = map(encryption?.ciphers ?? [], value => lc(value));
    if ('eap' in auth || '802.1x' in auth || '8021x' in auth)
        return 'enterprise';
    if ('wep' in auth || 'wep40' in ciphers || 'wep104' in ciphers ||
        (encryption?.enabled === true && !length(versions) && !('sae' in auth)))
        return 'wep';
    if (length(ciphers) == 1 && ciphers[0] == 'tkip')
        return 'tkip';
    if ('sae' in auth)
        return 'psk' in auth ? 'psk-sae' : 'sae';
    return 'psk' in auth && 2 in versions ? 'psk' : 'unsupported';
}

function band_24(bss) {
    const freq = bss.mhz ?? bss.frequency;
    if (freq != null)
        return freq >= 2412 && freq <= 2484;
    return bss.channel >= 1 && bss.channel <= 14;
}

function merge_scan(best, results, saved) {
    for (let bss in results) {
        if (type(bss?.ssid) != 'string' || !length(bss.ssid) || length(bss.ssid) > 32 ||
            !band_24(bss) || type(bss.signal) != 'int')
            continue;
        const id = hexenc(bss.ssid);
        if (best[id] && best[id].dbm >= bss.signal)
            continue;
        // R118c: iwinfo's quality is dBm + 110 held between 0 and 70; the page draws LuCI's icon from it
        best[id] = {
            ssid_hex: id, name: display_name(id), dbm: bss.signal, saved: id in saved,
            quality: max(0, min(70, bss.signal + 110)),
            signal: bss.signal >= -65 ? 'Good' : (bss.signal >= -80 ? 'Fair' : 'Weak'),
            security: scan_security(bss.encryption)
        };
    }
}

function scan(action, list) {
    const saved = map(list ?? [], entry => entry.ssid_hex);
    if (action == 'scan-saved' && list == null)
        return failure('list-unreadable');
    if (action == 'scan-saved' && !length(saved))
        return { ok: true, networks: [] };

    const uptime = () => int(split(fs.readfile(getenv('LW_UPTIME_FILE') ?? '/proc/uptime'), '.')[0]);
    const deadline = uptime() + int(ARGV[1]);
    const best = {};
    let success = false;
    for (let round = 0; round < (action == 'scan' ? 1 : 3); round++) {
        const left = min(28, deadline - uptime());
        if (left <= 0)
            break;
        const answer = call('/usr/libexec/lw-wifi-backup-action scan-round ' + left);
        if (type(answer?.results) != 'array')
            continue;
        success = true;
        merge_scan(best, answer.results, saved);
        if (!length(filter(saved, id => !best[id])))
            break;
    }
    return success ? { ok: true, networks: sort(values(best), (a, b) => b.dbm - a.dbm) }
        : failure('scan-failed');
}

function owned_section(uci, config, name, kind, options) {
    if (!uci.set(config, name, kind))
        return false;
    for (let key in options)
        if (!uci.set(config, name, key, options[key]))
            return false;
    return true;
}

// D420: libuci handles arbitrary SSID bytes and quoting without a key in argv or a UCI batch.
function station(add, id) {
    const uci = cursor(null, run + 'uci');
    const radio = 'radio0';
    const section = 'lwbackup';
    if (!add) {
        if (!uci.get('wireless', section))
            return true;
        const mode = uci.get('wireless', section, 'lw_original_htmode');
        if (mode && uci.get('wireless', radio, 'htmode') == replace(mode, /40[+-]?$/, '20'))
            if (!uci.set('wireless', radio, 'htmode', mode))
                return false;
        return uci.delete('wireless', section) && uci.commit('wireless');
    }

    const entry = filter(load_list() ?? [], row => row.ssid_hex == id)[0];
    const band = uci.get('wireless', radio, 'band');
    if (!entry || band != '2g' || uci.get('wireless', radio, 'disabled') == '1' ||
        uci.get('wireless', section))
        return false;
    const encryption = { open: 'none', psk: 'psk2', sae: 'sae', 'psk-sae': 'sae-mixed' };
    const mode = uci.get('wireless', radio, 'htmode');
    const options = {
        device: radio, mode: 'sta', ifname: 'lwbackup0', network: 'lwbackup',
        ssid: hexdec(id), encryption: encryption[entry.security]
    };
    if (entry.password)
        options.key = entry.password;
    if (match(mode ?? '', /^(HT|HE|EHT)40[+-]?$/)) {
        options.lw_original_htmode = mode;
        if (!uci.set('wireless', radio, 'htmode', replace(mode, /40[+-]?$/, '20')))
            return false;
    }
    return owned_section(uci, 'wireless', section, 'wifi-iface', options) && uci.commit('wireless');
}

// R124: lease routes stay in a private table, and DNS is available only as inactive data.
function lease_config(enable) {
    const uci = cursor(null, run + 'uci');
    if (!enable) {
        const device = uci.delete('network', 'lwbackup_dev');
        const iface = uci.delete('network', 'lwbackup');
        return (!device && !iface) || uci.commit('network');
    }
    return owned_section(uci, 'network', 'lwbackup_dev', 'device', {
        name: 'lwbackup0', ipv6: '0'
    }) && owned_section(uci, 'network', 'lwbackup', 'interface', {
        device: 'lwbackup0', proto: 'dhcp', ip4table: '184', peerdns: '0',
        classlessroute: '0', ipv6: '0', delegate: '0', iface6rd: '0'
    }) && uci.commit('network');
}

// R124: commit the undo data with the resolver change, so either both survive a cut or neither does.
function dns_switch(action) {
    const uci = cursor(null, run + 'uci');
    const journal = 'lw_backup_dns';
    const keys = ['resolvfile', 'noresolv', 'localuse', 'server', 'serversfile'];
    const saved = uci.get_all('dhcp', journal);
    if (action == 'dns-done')
        return !saved || (uci.delete('dhcp', journal) && uci.commit('dhcp'));
    if (action == 'dns-restore') {
        if (!saved)
            return true;
        for (let key in keys) {
            if (saved[key] != null) {
                if (!uci.set('dhcp', saved.instance, key, saved[key]))
                    return false;
            } else {
                uci.delete('dhcp', saved.instance, key);
            }
        }
        return uci.commit('dhcp');
    }

    let current;
    uci.foreach('dhcp', 'dnsmasq', row => {
        current ??= row;
    });
    if (!current || saved)
        return false;
    const options = { instance: current['.name'] };
    for (let key in keys)
        if (current[key] != null)
            options[key] = current[key];
    if (!owned_section(uci, 'dhcp', journal, 'lw_backup_dns', options))
        return false;
    uci.delete('dhcp', options.instance, 'server');
    uci.delete('dhcp', options.instance, 'serversfile');
    return uci.set('dhcp', options.instance, 'resolvfile', '/tmp/resolv.conf.d/lw-wifi-backup.conf') &&
        uci.set('dhcp', options.instance, 'noresolv', '0') &&
        uci.set('dhcp', options.instance, 'localuse', '1') && uci.commit('dhcp');
}

function publish(id, outcome) {
    if ((id != '-' && name_error(id)) || (outcome != '-' && !(outcome in outcomes)))
        return false;
    const state = runtime();
    state.outcomes ??= {};
    state.active ??= null;
    state.trying = outcome == 'Trying now';
    if (id != '-')
        state.outcomes[id] = outcome;
    if (outcome == 'In use') {
        if (!length(filter(load_list() ?? [], row => row.ssid_hex == id)))
            return false;
        state.active = id;
    }
    if (outcome == 'Worked last time')
        state.active = null;
    const path = run + 'outcomes.json';
    fs.unlink(path + '.new');
    return stage(path + '.new', sprintf('%J\n', state)) && fs.rename(path + '.new', path);
}

const action = ARGV[0];
// Internal lifecycle actions are root-only and bypass the public RPC dispatcher.
switch (action) {
case 'station-on':
case 'station-off':
    const changed = station(action == 'station-on', ARGV[1]);
    fs.unlink(run + 'uci/wireless');
    exit(changed ? 0 : 1);
case 'network-on':
case 'network-off':
    exit(lease_config(action == 'network-on') ? 0 : 1);
case 'station-retired':
    const radio = call('ubus -t 2 call network.wireless status')?.radio0;
    exit(radio?.pending === false &&
         !length(filter(radio.interfaces ?? [], row =>
             row.section == 'lwbackup' || row.ifname == 'lwbackup0')) ? 0 : 1);
case 'ap-ifname':
    print(ap_ifname() ?? '');
    exit(0);
case 'dns-on':
case 'dns-restore':
case 'dns-done':
    exit(dns_switch(action) ? 0 : 1);
case 'publish':
    exit(publish(ARGV[1], ARGV[2]) ? 0 : 1);
}

if (action == 'scan-round') {
    const iface = ap_ifname();
    // Only the validated AP ifname enters argv (R118c).
    const command = "ubus call iwinfo scan '{\"device\":\"%s\"}'";
    print(sprintf('%J\n', iface ? call(sprintf(command, iface)) : null));
    exit(0);
}

// The public helper holds list.lock for these actions. Scans release it before scanning.
const scanning = action in ['scan', 'scan-saved'];
// The list is published by atomic rename, so a scan can safely read the committed snapshot.
const clean = scanning || cleanup();
if (action == 'cleanup')
    exit(clean ? 0 : 1);
if (!clean) {
    print(sprintf('%J\n', failure(scanning ? 'scan-failed' :
        (action == 'read' ? 'list-unreadable' : 'write-failed'))));
    exit(0);
}

const list = load_list();
const result = action == 'read' ? read_list(list) :
    (scanning ? scan(action, list) : mutate(action, list));
print(sprintf('%J\n', result));
