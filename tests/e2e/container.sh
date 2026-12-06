#!/usr/bin/env bash
# End to end in a throwaway Debian or Ubuntu container, as root: the real installer run by an ordinary user through
# sudo, then the real installed stacks driven with the real pam_unix (a real password), then uninstall back to the
# stock bytes. It rewrites /etc/pam.d, so it refuses to run outside a container.
#   docker run --rm -v "$PWD:/src:ro" debian:testing bash /src/tests/e2e/container.sh
set -euo pipefail
SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
[[ -f /.dockerenv || -f /run/.containerenv || -n ${container:-} || ${CI:-} == true ]] ||
    { echo "refusing: this script rewrites /etc/pam.d; run it in a container" >&2; exit 1; }
[[ $EUID == 0 ]] || { echo "run as root inside the container" >&2; exit 1; }
export DEBIAN_FRONTEND=noninteractive LC_ALL=C
ID=$(sed -n 's/^ID=//p' /etc/os-release | tr -d '"')
case $ID in debian | ubuntu) ;; *) echo "unexpected distribution $ID" >&2; exit 1 ;; esac
PIN=482915 PASSWORD=alice-Password-1 WRONG=000000

# Universe holds libpam-pwdfile on Ubuntu; the official images enable it.
apt-get update -qq
apt-get install -y -qq --no-install-recommends sudo libpam-pwdfile whois python3 libpam-modules-bin >/dev/null
# The container has no GDM: put the stock gdm3 stacks in place; common-auth stays the image's own.
cp "$SRC/tests/fixtures/$ID/gdm-password" "$SRC/tests/fixtures/$ID/gdm-fingerprint" /etc/pam.d/
id alice >/dev/null 2>&1 || useradd -m alice
echo "alice:$PASSWORD" | chpasswd
echo 'alice ALL=(ALL) NOPASSWD:ALL' >/etc/sudoers.d/alice
rm -rf /home/alice/gdm-pin-unlock
cp -r "$SRC" /home/alice/gdm-pin-unlock
printf '%s\n%s\n' "$PIN" "$PIN" >/home/alice/tty
chown -R alice: /home/alice
cp -a /etc/pam.d /root/pam.d.before
as_alice() { runuser -u alice -- env HOME=/home/alice GDM_PIN_UNLOCK_TTY=/home/alice/tty "$@"; }

n=0 fails=0
check() {
    n=$((n + 1))
    local name=$1
    shift
    if "$@"; then echo "ok $n - $name"; else echo "not ok $n - $name"; fails=$((fails + 1)); fi
}
auth() { python3 -I "$SRC/lib/pam_auth.py" /etc/pam.d "$1" alice "$2" >/dev/null; }
refused() { local rc=0; auth "$1" "$2" || rc=$?; [[ $rc == 1 ]]; }

echo "== install as alice ($ID)"
as_alice /home/alice/gdm-pin-unlock/install.sh --yes
echo "== checks"
check "verify as root" /usr/local/sbin/gdm-pin-unlock verify
check "verify as alice" as_alice /usr/local/sbin/gdm-pin-unlock verify
check "PIN file is root:root 600" test "$(stat -c %a:%U:%G /etc/security/gdm-pin-unlock/pin.passwd)" = 600:root:root
check "only gdm-password and gdm-fingerprint changed" \
    test "$(diff -rq /root/pam.d.before /etc/pam.d | sort)" = "$(printf '%s\n' \
    'Files /root/pam.d.before/gdm-fingerprint and /etc/pam.d/gdm-fingerprint differ' \
    'Files /root/pam.d.before/gdm-password and /etc/pam.d/gdm-password differ')"
check "right PIN unlocks" auth gdm-password "$PIN"
check "real password unlocks" auth gdm-password "$PASSWORD"
check "wrong code refused" refused gdm-password "$WRONG"
for _ in 1 2 3 4 5; do auth gdm-password "$WRONG" || true; done
check "after 5 wrong codes the right PIN is refused" refused gdm-password "$PIN"
check "the counter survives in /var/lib" test -s /var/lib/gdm-pin-unlock/tally/alice
check "real password still unlocks" auth gdm-password "$PASSWORD"
check "PIN works again" auth gdm-password "$PIN"
check "the PIN is not a password elsewhere (login service)" refused login "$PIN"
# sudo drops GDM_PIN_UNLOCK_TTY (env_reset), so the test runs set-pin as root with the answers file.
printf '907153\n907153\n' >/root/tty
check "set-pin changes the PIN" env GDM_PIN_UNLOCK_TTY=/root/tty /usr/local/sbin/gdm-pin-unlock set-pin --user alice
check "old PIN refused" refused gdm-password "$PIN"
check "new PIN unlocks" auth gdm-password 907153
# Without the PIN module (package removed), the password must still work and nothing else must.
module=$(find /usr/lib /lib -xdev -name pam_pwdfile.so -print -quit)
mv "$module" "$module.away"
check "module gone: PIN refused" refused gdm-password 907153
check "module gone: password still unlocks" auth gdm-password "$PASSWORD"
mv "$module.away" "$module"
echo "== uninstall"
as_alice sudo /usr/local/sbin/gdm-pin-unlock uninstall
check "stacks back to the stock bytes" diff -r /root/pam.d.before /etc/pam.d
check "PIN refused after uninstall" refused gdm-password 907153
check "password unlocks after uninstall" auth gdm-password "$PASSWORD"
check "no file left" test ! -e /etc/security/gdm-pin-unlock -a ! -e /var/lib/gdm-pin-unlock -a ! -e /usr/local/lib/gdm-pin-unlock \
    -a ! -e /usr/local/libexec/gdm-pin-unlock-reset -a ! -L /usr/local/sbin/gdm-pin-unlock
echo "== guard: a package adds a module to common-auth after the install"
printf '%s\n%s\n' "$PIN" "$PIN" >/home/alice/tty
as_alice /home/alice/gdm-pin-unlock/install.sh --yes
check "the apt hook is installed" test -f /etc/apt/apt.conf.d/99gdm-pin-unlock
check "apt will run the guard" bash -c 'apt-config dump | grep -q "gdm-pin-unlock guard"'
check "right PIN unlocks before the change" auth gdm-password "$PIN"
cat >/usr/share/pam-configs/zz-gdm-pin-unlock-test <<'PROFILE'
Name: Test lockout added after the PIN install
Default: yes
Priority: 512
Auth-Type: Additional
Auth: required pam_faillock.so authsucc
PROFILE
pam-auth-update --package
check "common-auth now holds the new module" grep -q pam_faillock /etc/pam.d/common-auth
check "a dpkg run is all it takes" apt-get install -y -qq --reinstall libpam-pwdfile
check "the PIN lines were withdrawn" bash -c '! grep -q gdm-pin-unlock /etc/pam.d/gdm-password /etc/pam.d/gdm-fingerprint'
check "the right PIN no longer unlocks" refused gdm-password "$PIN"
rm -f /usr/share/pam-configs/zz-gdm-pin-unlock-test
pam-auth-update --package --force
check "the password still unlocks" auth gdm-password "$PASSWORD"
as_alice sudo /usr/local/sbin/gdm-pin-unlock uninstall
check "no guard file left" test ! -e /etc/apt/apt.conf.d/99gdm-pin-unlock
check "password unlocks after the second uninstall" auth gdm-password "$PASSWORD"
echo "1..$n"
((fails == 0))
