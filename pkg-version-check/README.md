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
$ cd ~/ansible/pkg-version-check     # the tool's folder (wherever you cloned it)
$ ./pkg-version-check.sh --check     # 1. what this machine needs
$ vi input/inventory.ini             # 2. your servers, one per line
$ ./pkg-version-check.sh java        # 3. run it (reports: ~/pkg-version-check-reports/)
```

- `java` finds every installed package with java in its name, in any case
  (`java-17-openjdk`, `java-17-openjdk-headless`, `tzdata-java`, ...).
- Several words in one run: `./pkg-version-check.sh java jdk python php`
  (or `java,jdk,python,php`)
- Exactly these names only: `./pkg-version-check.sh --exact openssl`
- Email the report: add `--email you@example.com` (or set `pkg_email_to` in
  `settings/settings.yml` to always send it)
- Only some servers: `-l web01,web02`; another list of servers: `-i FILE`

It ends by saying where the report is and what to type to read it.
The full guide: **usage.txt** (or **docs/USAGE.md**, the same guide, formatted).

## What the report says

The report has:

- **Run Summary**: when, what was searched for, how many of each status.
- **Package Summary**: ONE line per server and word, however many packages
  match (all the `python3-*` packages are one line):

  ```text
  Server                       Search   Found   Latest available       Status
  web01.example.com            java         0   N/A - Not installed    NOT INSTALLED
  web01.example.com            python      97   Update available (2)   UPDATE AVAILABLE
  ```

  *Latest available* says **Update available (N)** if any of those packages
  has a newer version, **Up to date** if none has, **N/A - Not installed** if nothing
  installed matches.
- **Updates Available**: only the packages that have a newer version
  (server, package, installed, latest).
- **A page per server**: every package found, grouped by the word that
  found it. Each group has a heading, e.g. `python: 97 packages found, all
  up to date`, coloured (web page and PDF) by how it stands:

  | Colour | Means |
  |---|---|
  | green | all up to date, or nothing installed |
  | red | at least one package has an update available (or the server could not be checked) |
  | amber | some installed packages are in no repository |

  Under it: each package, every installed version, the newest available,
  and any errors.

The status of a line:

| Status | Means |
|---|---|
| UP TO DATE | installed, and the newest the repositories offer |
| UPDATE AVAILABLE | installed, and a newer version is available |
| NOT IN REPOS | installed, but no repository the server uses has it |
| NOT INSTALLED | nothing installed matches the word; Latest available is "N/A - Not installed" |
| NOT FOUND | nothing installed matches and no repository has it (check the spelling) |
| UNREACHABLE | could not log in to the server (SSH) |
| FAILED | logged in, but the look-up did not work (see its Errors) |

## What is where

- `pkg-version-check.sh`: the one script you run (`--help` for every option)
- `input/inventory.ini`: your servers
- `settings/settings.yml`: how the tool behaves (customer name, email,
  exact or "contains" search, refresh, one page per server or not)
- `ansible/`: the playbook (`pkg-version-check.yml`) and the report templates
- `lib/pkg-query.sh`: what runs on each server (read-only)
- `lib/make-pdf.py`, `lib/send-report.sh`: draw the PDF, build and send the
  email (the same programs as kernel-report and snap-patch-reboot-check)
- `docs/`: `USAGE.md` (the guide, formatted) and `requirements.txt`
- `tools/usage-to-md.py`: makes docs/USAGE.md from usage.txt (edit usage.txt)

What you edit is in two places: `input/` (your servers) and
`settings/settings.yml`. You do not need to touch the rest.

Reports are never written inside this folder (it is in git): run from here,
they go to `~/pkg-version-check-reports/`; from another folder, there.

## Getting it (from git)

```text
$ git clone <the repository address>
$ cd ansible/pkg-version-check && ./pkg-version-check.sh --check
```

then follow usage.txt, "SETUP". It runs from wherever it is cloned. Nothing
about a site is in git: `input/inventory.ini` is yours (git ignores it; the
first run makes it from `input/inventory.example.ini`), and the reports go
to `~/pkg-version-check-reports/`. Keep `pkg_customer_name` and the email
addresses in `settings/settings.yml` empty in git.

## Needs

On this machine (the "Ansible host"): `ansible-playbook` (ansible-core 2.12
or newer), `python3`, an SSH key, and, to email, a working
`/usr/sbin/sendmail`. `./pkg-version-check.sh --check` checks them all.
The full list, with which ansible-core to use for RHEL 8 servers:
**docs/requirements.txt**.
On the servers: SSH with your key, Python (as for any Ansible), and sudo,
only to refresh the package lists first (`--no-refresh` needs no sudo).
