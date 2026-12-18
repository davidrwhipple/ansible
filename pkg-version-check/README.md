# pkg-version-check

Shows, for every Linux server in a list, **which packages are installed**
whose name contains a word you give (e.g. `java`), **which version**, and
**the newest version its own repositories offer**. It changes nothing on the
servers. It writes a report (text, web page and PDF) in the same
blue-and-white style as snap-patch-reboot-check, and can email it.

Works with RHEL 8/9/10 (and Rocky, AlmaLinux, Oracle Linux, CentOS Stream),
which use dnf, and Ubuntu, which uses apt.

## Start here

```text
$ cd ~/pkg-version-check && ./pkg-version-check.sh --check      # 1. what this machine needs
$ vi input/inventory.ini                        # 2. your servers, one per line
$ cd ~/patch-reports                            # 3. reports are saved where you are
$ ~/pkg-version-check/pkg-version-check.sh java                 # 4. run it
```

- `java` finds every installed package with java in its name, in any case
  (`java-17-openjdk`, `java-17-openjdk-headless`, `tzdata-java`, ...).
- Several words: `~/pkg-version-check/pkg-version-check.sh java python`
- Exactly these names only: `~/pkg-version-check/pkg-version-check.sh --exact openssl`
- Email the report: add `--email you@example.com` (or set `pkg_email_to` in
  `settings/settings.yml` to always send it)
- Only some servers: `-l web01,web02`; another list of servers: `-i FILE`

It ends by saying where the report is and what to type to read it.
The full guide: **usage.txt**.

## What the report says

One line per server and package found, with one of these statuses:

| Status | Means |
|---|---|
| UP TO DATE | installed, and it is the newest the repositories offer |
| UPDATE AVAILABLE | installed, and a newer version is available |
| NOT IN REPOS | installed, but no repository the server uses has it |
| NOT INSTALLED | nothing installed matches the word (shown as `*java*`); Latest available is N/A |
| NOT FOUND | nothing installed matches and no repository has it (check the spelling) |
| UNREACHABLE | could not log in to the server (SSH) |
| FAILED | logged in, but the look-up did not work (see its Errors) |

The report has a **Run Summary**, a **Package Summary** (grouped by server),
then a page per server with every installed version, the newest available,
and any errors.

## What is where

- `pkg-version-check.sh`: the one script you run (`--help` for every option)
- `input/inventory.ini`: your servers
- `settings/settings.yml`: how the tool behaves (customer name, email,
  exact or "contains" search, refresh, one page per server or not)
- `ansible/`: the playbook (`pkg-version-check.yml`) and the report templates
- `lib/pkg-query.sh`: what runs on each server (read-only)
- `lib/make-pdf.py`, `lib/send-report.sh`: draw the PDF, build and send the
  email (the same programs as snap-patch-reboot-check)
- `tools/make-package.sh`: pack the tool for another client

Reports are never written inside this folder (it is copied between
clients): run it from another folder, or they go to `~/pkg-version-check-reports/`.

## Setting it up at another client

```text
$ ~/pkg-version-check/tools/make-package.sh ~/     # -> ~/pkg-version-check-YYYY-MM-DD_HH-MM.tar.gz
```

The tarball holds the tool only: no servers (only the empty example), no
customer name, no email addresses, no reports. At the other client:

```text
$ tar -xzf pkg-version-check-YYYY-MM-DD_HH-MM.tar.gz -C ~
$ cd ~/pkg-version-check && ./pkg-version-check.sh --check
```

then follow usage.txt, "SETUP".

## Needs

On this machine (the "Ansible host"): `ansible-playbook` (ansible-core 2.12
or newer), `python3`, an SSH key, and, to email, a working
`/usr/sbin/sendmail`. `./pkg-version-check.sh --check` checks them all.
On the servers: SSH with your key, Python (as for any Ansible), and sudo,
only to refresh the package lists first (`--no-refresh` needs no sudo).
