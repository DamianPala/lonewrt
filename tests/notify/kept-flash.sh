# R37f, D359: restore the bot files selected by stock sysupgrade. The replacement chat
# gets a greeting, with no queued SMS or notices from the previous installation.
# shellcheck source=tests/lib.sh
. /fw/tests/lib.sh
# shellcheck source=tests/notify/helpers.inc
. /fw/tests/notify/helpers.inc

notify_setup ''
lw_net up down
errors=
for scenario in chat notices marker; do
    rm -rf /etc/lw-notify
    rm -f "$G"/sent/*
    kb_mark
    if [ "$scenario" = marker ]; then
        # The only retained bot file is the start marker of the earlier installation.
        rm -f /etc/lw-notify/*
        touch /etc/lw-notify/started
    else
        data_since '2026-11-01 12:00'
    fi
    if [ "$scenario" = marker ]; then
        :
    elif [ "$scenario" = chat ]; then
        mkdir -p /etc/lw-notify/queue
        echo 'Queued SMS for the old chat' >/etc/lw-notify/queue/000001-fakesms
    else
        # The old greeting and both notices can still be due when Telegram is down.
        rm -f /etc/lw-notify/keyboard
        touch /etc/lw-notify/reset-note
        printf 'name=Alice\nwall=0\nntp=0\nboot=old-boot\nup=0\nvia=tg\n' >/etc/lw-notify/reboot
    fi

    sysupgrade -l >"$T/keep-files"
    grep '^/etc/lw-notify/' "$T/keep-files" | cut -c2- >"$T/keep-bot"
    tar -cf "$T/kept.tar" -C / -T "$T/keep-bot"
    rm -rf /etc/lw-notify
    tar -xf "$T/kept.tar" -C /
    TG_CHAT=$TG_OTHER
    uci set lonewrt.notify.chat="$TG_CHAT"
    uci commit lonewrt
    reboot_sim 60
    ntp_on
    passes 2

    texts=$(for f in "$G"/sent/*.text; do [ ! -f "$f" ] || cat "$f"; done)
    case $texts in *'Queued SMS for the old chat'*) errors="$errors queued SMS replayed";; esac
    case $texts in *'Router was reset'*) errors="$errors reset notice replayed";; esac
    case $texts in *'Alice'*) errors="$errors reboot notice replayed";; esac
    case $texts in *'The router bot is ready'*) ;; *) errors="$errors greeting missing";; esac
    if [ -z "$errors" ]; then
        expect_sent 1
        expect_last 'The router bot is ready'
    fi
    [ "$scenario" = marker ] ||
        lw_expect_eq "$(cat /etc/lw-notify/data-since)" '2026-11-01 12:00' "kept data-since marker"
done

# A button reset: nothing kept, so the note goes out and the start marker is written again.
rm -rf /etc/lw-notify
rm -f "$G"/sent/*
reboot_sim 60
passes 2
texts=$(for f in "$G"/sent/*.text; do [ ! -f "$f" ] || cat "$f"; done)
case $texts in *'Router was reset'*) ;; *) errors="$errors reset note missing after a reset";; esac
[ -e /etc/lw-notify/started ] || errors="$errors start marker not written"
[ -z "$errors" ] || lw_fail "$errors"
echo ok
