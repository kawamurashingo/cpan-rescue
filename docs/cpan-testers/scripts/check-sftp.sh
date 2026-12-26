#!/bin/sh
# Proxmox host. Check temporary candidates only. No key installation or reload.
set -eu
for vm in 151 152; do
  echo "=== VM $vm ==="
  response=$(timeout 20 qm guest exec "$vm" -- /bin/sh -eu -c '
case "$1" in
  151) u=cpanpush; opts="-d /drop -u 077" ;;
  152) u=cpanpull; opts="-R -d /export" ;;
  *) exit 1 ;;
esac
src=10.$1.0.1
cfg=/etc/ssh/sshd_config
sshd=/usr/sbin/sshd
umask 077
t=$(mktemp -d /etc/ssh/cpan-check.XXXXXXXX)
trap "rm -f $t/test $t/old $t/new; rmdir $t" EXIT
cat "$cfg" > "$t/test"
cat >> "$t/test" <<EOF

Match User $u
    AllowUsers $u@$src
    AuthenticationMethods publickey
    AuthorizedKeysFile /etc/ssh/cpan-keys/%u
    ChrootDirectory /var/cpan-sftp
    ForceCommand internal-sftp $opts
    DisableForwarding yes
    PermitTTY no
    PermitUserRC no
EOF
$sshd -t -f "$t/test"
ctx=host=pve,addr=$src
$sshd -T -f "$cfg" -C user=root,$ctx > "$t/old"
$sshd -T -f "$t/test" -C user=root,$ctx > "$t/new"
cmp -s "$t/old" "$t/new" || exit 1
echo "root unchanged"
$sshd -T -f "$t/test" -C user=$u,$ctx > "$t/new"
for option in "allowusers $u@$src" "authenticationmethods publickey" \
  "authorizedkeysfile /etc/ssh/cpan-keys/%u" "chrootdirectory /var/cpan-sftp" \
  "forcecommand internal-sftp $opts" "disableforwarding yes" \
  "permittty no" "permituserrc no"
do
  grep -Fx "$option" "$t/new" || { echo "Missing: $option"; exit 1; }
done
echo "CANDIDATE OK"
' sh "$vm")
  printf "%s\n" "$response"
  printf "%s\n" "$response" | python3 -c '
import json,sys
r=json.load(sys.stdin)
if (r.get("exitcode") != 0 or r.get("exited") != 1 or r.get("out-truncated")
        or r.get("err-data") or "CANDIDATE OK" not in r.get("out-data","")):
    sys.exit("Guest check incomplete; stop")
'
done
