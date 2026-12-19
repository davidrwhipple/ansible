# pkg-version-validate

Shows, for every Linux server in a list, **which packages are installed**
whose name contains a word you give (e.g. `java`), **which version**, and
**the newest version its own repositories offer**. It changes nothing on the
servers. It writes a report (text, web page and PDF) in the same
blue-and-white style as snap-patch-reboot-validate, and can email it.

Works with RHEL 8/9/10 (and Rocky, AlmaLinux, Oracle Linux, CentOS Stream),
which use dnf, and Ubuntu, which uses apt.

## Start here

First **prepare**, with steps 1 to 3: they are the same in all three tools
(kernel-report, pkg-version-validate and snap-patch-reboot-validate). Then
**step 4**, this tool's own. One script each; the number in the name is the
order:

| Step | Script | What it does | When |
|---|---|---|---|
| 1 | `./1-requirements.sh` | check / install what this machine needs | once |
| 2 | `./2-test-ssh.sh` | test SSH: your key logs in to every server listed | once |
| 3 | `./3-test-email.sh` | test email: the address that works gets every report | once |
| 4a | `./4a-report-packages.sh` | the package report (changes nothing) | every time |

Every script shows where you are (**PROCEDURE STEP 2 OF 4**, ... **STEP 4a OF
4**) and ends with a **NEXT** line that says exactly what to type next. Each
check a step makes is also its own small script in `checks/` (e.g.
`checks/2b-ssh-login.sh`), which you can run alone.

Every time, in the tool's folder (reports go to `~/pkg-version-validate-reports/`):

```text
$ ./4a-report-packages.sh java     # the report for every package with java in its name
```

- `java` finds every installed package with java in its name, in any case
  (`java-17-openjdk`, `java-17-openjdk-headless`, `tzdata-java`, ...).
- Several words in one run: `./4a-report-packages.sh java jdk python php`
  (or `java,jdk,python,php`)
- Exactly these names only: `./4a-report-packages.sh --exact openssl`
- Email: every report goes to the address step 3 tested; `--email ADDR` for
  another one, `--no-email` for none
- Only some servers: `-l web01.example.com,web02.example.com`; another list of servers: `-i FILE`

The full guide, step by step: **usage.txt** (or **docs/USAGE.md**, the same guide,
formatted). You do not need to know Ansible: the scripts run it for you.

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
  installed matches. Per package, it is what an update (`dnf update` /
  `apt upgrade`) would leave: the newer version, else the installed one.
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

On top: the step scripts, `README.md` and `usage.txt` (the guide).

What you edit is in two folders:

- `input/`: what each run works on.
  - `inventory.ini`: your servers (or your own list: set `pkg_inventory_file`
    in `settings/settings.yml`; step 2 can do it for you)
  - `request.json`: optional: a ticket (on the report), and who gets a
    copy of the email (cc)
- `settings/settings.yml`: how the tool behaves (all settings), and the address
  that passed the email test (`pkg_email_to`, saved by step 3)

The rest is in folders you do not need to touch: `checks/` (the single
checks), `docs/` (`USAGE.md`, `requirements.txt`), `lib/` (helper programs:
`pkg-query.sh`, what runs on each server, read-only; `make-pdf.py` and
`send-report.sh`, the same as in the other two tools), `ansible/` (the
playbook and the report templates) and `tools/` (for maintainers).

Reports are never written inside this folder (it is in git): run from here,
they go to `~/pkg-version-validate-reports/`; from another folder, there.

## Getting it (from git)

```text
$ git clone <the repository address>
$ cd ansible/pkg-version-validate && ./1-requirements.sh
```

then follow usage.txt, "PREPARE". It runs from wherever it is cloned. Nothing
about a site is in git: `input/inventory.ini` is yours (git ignores it; the
first run makes it from `input/inventory.example.ini`), and the reports go
to `~/pkg-version-validate-reports/`. Keep `pkg_customer_name` and the email
addresses in `settings/settings.yml` empty in git.

## Needs

On this machine (the "Ansible host"): `ansible-playbook` (ansible-core 2.12
or newer), `python3`, an SSH key, and, to email, a working
`/usr/sbin/sendmail`. `./1-requirements.sh` checks them all (and
`--install` installs what is missing).
The full list, with which ansible-core to use for RHEL 8 servers:
**docs/requirements.txt**.
On the servers: SSH with your key, Python (as for any Ansible), and sudo,
only to refresh the package lists first (`--no-refresh` needs no sudo).
