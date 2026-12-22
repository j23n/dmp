#!/usr/bin/env bash
# Runs a command next to a local mail server: Dovecot for IMAP and smtp.py for SMTP, on localhost,
# with a fresh mailbox that is deleted afterwards.
#
#   tools/mail-server/run.sh swift test --filter MailServerTests
#
# It needs Python 3 and Dovecot 2.3 (Ubuntu: dovecot-imapd). The command finds the server through
# MAIL_TEST_IMAP_PORT and MAIL_TEST_SMTP_PORT.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
command -v dovecot >/dev/null || { echo "Dovecot is missing: sudo apt-get install dovecot-imapd"; exit 1; }
export MAIL_TEST_IMAP_PORT="${MAIL_TEST_IMAP_PORT:-31143}" MAIL_TEST_SMTP_PORT="${MAIL_TEST_SMTP_PORT:-31025}"
work="$(mktemp -d /tmp/mail-server.XXXXXX)"
chmod 755 "$work"
mkdir -m 777 "$work/mail"

# Dovecot keeps no mail as root. As another user it can only be that user.
if [ "$(id -u)" = 0 ]; then
  owner=nobody group=nogroup internal=dovecot login=dovenull
else
  owner="$(id -un)" group="$(id -gn)" internal="$owner" login="$owner"
fi
cat > "$work/dovecot.conf" <<CONF
protocols = imap
listen = 127.0.0.1
base_dir = $work/run
state_dir = $work/state
log_path = $work/dovecot.log
ssl = no
disable_plaintext_auth = no
auth_mechanisms = plain
default_internal_user = $internal
default_internal_group = $([ "$(id -u)" = 0 ] && echo dovecot || echo "$group")
default_login_user = $login
first_valid_uid = 1
mail_location = maildir:$work/mail/%u/Maildir
passdb {
  driver = static
  args = password=pässword
}
userdb {
  driver = static
  args = uid=$owner gid=$group home=$work/mail/%u
}
namespace inbox {
  inbox = yes
  separator = /
  mailbox Drafts {
    special_use = \Drafts
    auto = create
  }
  mailbox Junk {
    special_use = \Junk
    auto = create
  }
  mailbox Trash {
    special_use = \Trash
    auto = create
  }
  mailbox Sent {
    special_use = \Sent
    auto = create
  }
}
service imap-login {
  chroot =
  inet_listener imap {
    port = $MAIL_TEST_IMAP_PORT
  }
  inet_listener imaps {
    port = 0
  }
}
service anvil {
  chroot =
}
CONF

dovecot -F -c "$work/dovecot.conf" & imap=$!
python3 "$here/smtp.py" "$MAIL_TEST_SMTP_PORT" "$work/mail" & smtp=$!
trap 'kill $imap $smtp 2>/dev/null || true; wait 2>/dev/null || true; rm -rf "$work"' EXIT
for port in $MAIL_TEST_IMAP_PORT $MAIL_TEST_SMTP_PORT; do
  for _ in $(seq 50); do (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null && break; sleep 0.1; done
done

status=0
"$@" || status=$?
if [ $status != 0 ]; then echo "--- Dovecot's log"; tail -20 "$work/dovecot.log" || true; fi
exit $status
