# FreeBSD CPAN Testers relay pilot

These programs are for the VM 151 / VM 152 reference installation. They do not use QEMU Guest Agent. A dry run reads the two SFTP indexes, without moving report bodies or changing queues. No cron job or permission to publish is installed by downloading these files.

## Optional VM 151 count-only audit

Run [install-audit.pl](install-audit.pl) with --check as FreeBSD root. After checking the counts, --install adds a separate /usr/local/libexec/cpan-audit.pl and /etc/cron.d/cpan-audit at minutes 12,27,42,57. Keep the ledger schedule. Do not also schedule review. --disable removes only the matching audit schedule. Check /var/log/messages for cpan-audit. The job logs aggregate counts and status, never approvals or report text. MANUAL_REVIEW means at least one report awaits review, even if zero keywords matched. An empty result is EMPTY. Nonzero exit means investigate. Run review, classify and focus separately on the pinned batch before considering any submission.

## VM 152 limited export pilot

Run [install-export.pl](install-export.pl) on the smoker as root with --check. Inspect retained, limit and max_add. The --install option adds up to five snapshots immediately, then schedules publish-limited at minutes 02,17,32,47. The pinned guest verifies retained digests before each update. At 15 retained blobs (including sent and staged) it refreshes only the catalog. This is a trial storage budget, independent of VM 151 pending slots. It does not remove files or replenish capacity when reports are sent. Never schedule the uncapped publish mode. Monitor /var/log/messages for cpan-export and check catalog.v1 mtime. --disable removes only the matching schedule. Do not manually run publish while scheduled.

## VM 151 ledger-only scheduler

Run [install-ledger.pl](install-ledger.pl) as FreeBSD root with --check first. Run --install only after preflight succeeds. It checks for conflicting cron entries, verifies the pinned 161b18f guest.pl, runs history, refreshes sent.v1, then creates /etc/cron.d/cpan-ledger. Do not also add the example ledger line. Check /var/log/messages for cpan-ledger and the timestamp on /var/cpan-sftp/drop/sent.v1. The schedule runs at 00,15,30,45 and never invokes the sender. --disable removes only the matching cron file. If queues are nonempty the refresh fails, leaving the last ledger in place. Review failures before relying on the index.

## PVE-only schedule installer

Use [install-pve.py](install-pve.py) on PVE as root with the verified relay.py from 161b18f. Run `python3 -I install-pve.py --check RELAY_FILE FP151 FP152` then replace --check with --install to enable the job. Both verify the relay digest and run a read-only SFTP check. The installer checks common cron locations for conflicts, not arbitrary wrappers or systemd timers. Do not also install the example host job below.

The job in /etc/cron.d/cpan-relay runs at minutes 06, 21, 36 and 51, logs to the cpan-relay journal tag and runs only --bounded. Check `journalctl -t cpan-relay -n 10 --no-pager`. To remove that schedule run `python3 -I install-pve.py --disable`. The relay file, keys, guest snapshots and any running job remain untouched. This job neither refreshes guest indexes nor submits reports.

## First run

Use reviewed copies pinned to a Git commit, verify the SHA-256 on each machine, and run from a directory protected from test accounts. Guest modes require FreeBSD root for the initial privilege separation. The host requires Python 3, OpenSSH and the existing pair of transfer keys. Keep both pinned ED25519 **server** fingerprints separately from the client keys. Do not trust a new network fingerprint automatically.

1. On VM 151, run `/usr/local/bin/perl guest.pl ledger`. The cpansend worker reads the local queue. The cpanpush side replaces only `/drop/sent.v1` with hashed distribution/version IDs. Any pending queue entry, malformed history, or missing confirmed Clean 0.07 entry stops the job. The count of sent files is not hardcoded.
2. On VM 152, run `/usr/local/bin/perl guest.pl catalog`. Only a metadata file, `/export/catalog.v1`, is published. The cpansmoke worker reads the reports directory directly, not hold/. For counters without producing either index use history on 151 and inventory on 152.
3. On Proxmox, run `python3 relay.py --check "$FP151" "$FP152"`. The host reads both indexes and lists the isolated drop area. It does not call either sender. Indexes include unsalted hashes, so keep them private. A stale ledger may affect counts; always refresh before interpreting them. The authoritative decision is made against the local queues again.

## Transfer pilot

VM 152 publish adds at most five 256 KiB-or-smaller snapshots per run. It accepts only stable files at least five minutes old with matching filename, PASS Subject, amd64-freebsd-thread-multi, 15.1-release-p6 and one Perl header. File-Marker-0.14 is excluded. One file per case-insensitive distribution/version is selected in reverse filename order. This intentionally groups across Perl versions. The separate source may export a previously sent item locally, but the host skips matching history and staged keys. Use the guest output to investigate held reports rather than assuming they failed smoke tests.

Run publish on 152, then --relay on the host, then review on 151. The host checks the catalog hashes and Subject, uploads to a random temporary destination, verifies the readback, then renames it to a .ready entry. Only up to five new reports move per run. A partial transfer may leave a .part-* entry, which review ignores. Do not delete arbitrary staging files. Review checks hashes and local history independently. Interactive review prints at most five candidate digests. Neither an index nor a filename is proof of authority to post.

## Bounded staging before scheduling

Use `--check` first. It reports staged_sent (retained staged keys also in the ledger), pending (all staged keys absent from the ledger), slots and pending_outside_catalog. A zero already_staged count does not mean drop is empty. Incomplete .part-* files and duplicate or invalid .ready entries stop inspection. Preserve them for manual reconciliation.

For recurring host jobs, use `--bounded` to limit the total pending count to five across runs with a single host writer. The legacy --relay limit applies only per invocation. Classify, focus and pilot now exclude previously sent keys using local sender history before matching the pending manifest. No staging files are removed. The host limit does not constrain VM 152 export growth. Use the limited export pilot above for scheduling. No job here authorizes public submissions.

## Optional scheduling after live checks

Use root-owned, non-writable paths. Install guest.pl at /usr/local/libexec/cpan-relay.pl on each guest and relay.py at /usr/local/sbin/cpan-relay.py on Proxmox. Use only the applicable example lines in the corresponding **system** crontab. Avoid duplicates. The example assumes synchronized clocks and schedules are in the same time zone; the guests may display different time zones. Keep cron mail monitored or route nonzero exits to an existing alert system. No external notification endpoint is configured.

~~~cron
# VM 151
0,15,30,45 * * * * root /usr/local/bin/perl /usr/local/libexec/cpan-relay.pl ledger
10,25,40,55 * * * * root /usr/local/bin/perl /usr/local/libexec/cpan-relay.pl review
# VM 152
# 2,17,32,47 * * * * root /usr/local/bin/perl /usr/local/libexec/cpan-relay.pl publish-limited
# Proxmox only. Replace both placeholders with independently verified fingerprints.
6,21,36,51 * * * * root /usr/bin/python3 /usr/local/sbin/cpan-relay.py --bounded SHA256:FP151 SHA256:FP152
~~~

Check available capacity and growth of export, drop, source and sent. Guest jobs stop at 85% disk use or below 2 GiB free. No automatic pruning is implemented. The checks cannot detect a guest or cron daemon that never runs. Use external monitoring for that failure mode.

## Explicitly approved reports only

Do not enable dispatch until the operator authorizes publication, reviews the actual reports (including addresses, paths and test output), checks the deployed send-batch.pl, and verifies no competing senders or queue writers run. Never derive the approval file from incoming data automatically. No approval list is included.

The optional /etc/cpan-relay.approved on VM 151 must be a root-owned regular file, mode 0600, one approved lowercase SHA-256 per line. Review a private copy in a safe viewer and compare the digest of the reviewed bytes. A simple list of digests can name multiple items. Distribution history and permanent .relay-attempt-* markers suppress repeat attempts. Dispatch rechecks the content and active queues and invokes only the existing 1496-byte, 0700 cpansend sender. Size and permissions are sanity checks, not code verification. Local queue names use admission time and PID. The payload is unchanged. A dedicated sender is required because the existing batch program can consume all incoming files. No other writers may operate concurrently.

Manual invocation after approval is `/usr/local/bin/perl /usr/local/libexec/cpan-relay.pl dispatch`. Optional system cron entry for VM 151 only, once separately authorized and tested:

~~~cron
# 12,27,42,57 * * * * root /usr/local/bin/perl /usr/local/libexec/cpan-relay.pl dispatch
~~~

One report per dispatch invocation. If any outcome is ambiguous, keep the local sent history and attempt markers. Never automatically retry inflight. Stop by removing the dispatch cron line first, then remove the other pilot lines. Preserve the files for reconciliation. Local success does not establish public listing.

## Manual five-report pilot

Use only after content review and explicit approval of all five reports. Check the existing sender locally and exclude concurrent senders. From a root-owned 0700 temporary directory run `guest.pl pilot MANIFEST_SHA256` with a 0600 root-owned file named `approved.once`. Its first line is the reviewed send-batch.pl SHA256. The next five lines are explicitly approved report SHA256 values in submission order. Never populate approvals from untrusted staging. The manifest digest covers just the five sorted lowercase report hashes with LF after each. The exact staged set must match.

Pilot consumes the temporary file after preflight. Each child checks its single approved digest, rechecks the sender digest and runs the existing dispatch checks. A failure can leave a partially completed batch. Never retry automatically. Inspect incoming, inflight, sent and attempt markers first. Neither cron nor the persistent approval file is configured by this mode.

## Read-only staged archive comparison

On VM 151 run the new guest.pl with `reconcile` separately from the installed scheduler. It checks staged files as cpanpush, compares the distribution keys and full SHA256 digests against the locked sent history as cpansend, and reports exact, pending and ambiguous counts. A changed copy of an already-sent distribution or ambiguous archive is a hold. This comparison neither authorizes deletion nor changes the queues. It does not verify VM 152 export blobs.

## Fixture test

Run `python3 test-local.py` as an unprivileged Linux user with Perl and /usr/lib/openssh/sftp-server. It uses temporary directories, substituted UID operations, OpenSSH direct mode and a local stub sender. No live SSH login, FreeBSD account transition, cron schedule or external post is tested.
