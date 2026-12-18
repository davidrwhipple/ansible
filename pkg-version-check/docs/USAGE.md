# Pkg-version-check: how to use it

<!-- Made from usage.txt by tools/usage-to-md.py: edit usage.txt instead. -->

```text
WHAT THIS TOOL DOES
WORDS YOU WILL SEE
SETUP (do once)
RUNNING IT
READING THE REPORT
WHEN SOMETHING GOES WRONG
OPTIONS, SETTINGS AND FILES
```

## What this tool does

```text
You give it a word, for example  java . For every server in your list
it finds:

    - every package INSTALLED whose name contains that word
      (any case: java finds java-17-openjdk, java-17-openjdk-headless,
      tzdata-java ...)
    - the version of each one that is installed
    - the NEWEST version the server's own repositories offer
```

and writes a report: text, web page (HTML) and PDF. It can email it.

It changes NOTHING on the servers: it installs nothing, updates nothing,
restarts nothing. (It only refreshes the lists of available packages
first, so "newest" is up to date; see --no-refresh.)

Works on RHEL 8, 9, 10 (and Rocky, AlmaLinux, Oracle Linux, CentOS
Stream), which use dnf, and Ubuntu, which uses apt.

## Words you will see

```text
package        a piece of software installed with dnf or apt,
               e.g. openssl, bash, kernel
version        which release of a package, e.g. 1:1.1.1k-19.el8_10
               (RHEL) or 3.0.13-0ubuntu3.18 (Ubuntu)
repository     a place a server downloads packages from
               (e.g. rhel-9-for-x86_64-baseos-rpms, or
               archive.ubuntu.com noble-updates/main)
inventory      a text file listing the servers
Ansible host   the Linux machine you run this tool FROM
Ansible        the program that logs in to the servers and asks them.
               You do not need to know it: pkg-version-check.sh runs it
```

## Setup (do once)

Lines that start with "$" are commands: type them without the "$".

### Before you start: Get the tool (from git)

```text
Ask whoever looks after the tool for the repository address
(it ends in .git), then:

$ cd ~
$ git clone <the repository address>
$ cd ansible/pkg-version-check
$ ls

You should see:  pkg-version-check.sh  usage.txt  input  settings  (and more)

(git clone asks for a login, or says "Permission denied"? Ask
whoever looks after the tool to give you access to the repository.)

This folder is "the tool's folder": every command in this guide
is typed there. It can be anywhere; to go back to it later:
$ cd ~/ansible/pkg-version-check

Your own list of servers is not in git, so a git pull never
changes it: input/inventory.ini is made (from
input/inventory.example.ini) the first time you run the tool.

Already have it? Get the newest version:
$ git pull
```

1. Check this machine has what the tool needs:

```text
   $ ./pkg-version-check.sh --check

Every line should say [ OK ]. A [MISS] line says how to fix it.
(Everything the tool needs is listed in docs/requirements.txt.)
```

2. Your SSH key must let you log in to every server. Test one:

```text
      $ ssh app01.example.com

   You should get in WITHOUT a password. Type  exit  to come back.
   If it asks for a password, copy your key there once:

      $ ssh-copy-id app01.example.com

3. List your servers, one per line, in  input/inventory.ini  (it is
   yours: git ignores it; step 1 made it from inventory.example.ini):

      $ vi input/inventory.ini

   In vi: press  i  to type; when done press  Esc  then type  :wq  and
   Enter. A server whose name is not in DNS gets its address too:

      db01.example.com  ip=192.168.1.20
```

4. Optional, in settings/settings.yml:

```text
   pkg_customer_name: "Acme Corp"        on top of every report
   pkg_email_to: "ops@example.com"       email every report there

Then check again:   ./pkg-version-check.sh --check
```

## Running it

In the tool's folder, type the tool and the word to look for (the
reports go to ~/pkg-version-check-reports/):

```text
$ ./pkg-version-check.sh java
```

You see what it is about to do, then (unless you gave --no-refresh) it
asks:

```text
BECOME password:
```

This is your sudo password. If sudo needs none, just press Enter.

More than one word in one run: put them all on the line, with spaces
or commas between them:

```text
$ ./pkg-version-check.sh java jdk python php
$ ./pkg-version-check.sh java,jdk,python,php
```

Exactly these package names only (not "contains"):

```text
$ ./pkg-version-check.sh --exact openssl httpd
```

Only some servers:

```text
$ ./pkg-version-check.sh -l app01,db01 java
```

Email the report as well:

```text
$ ./pkg-version-check.sh java --email you@example.com
```

At the end it prints where the report is, and the line to type to read
it, e.g.:

```text
NEXT, to read the report, type:   less ~/pkg-version-check-reports/2026-12-18-pkg-version-check/pkg-version-check-java-20261218-095522.txt
```

(In less: space = next page, q = quit.) The .html and .pdf files are in
the same folder: open them in a web browser / PDF reader, or attach them
to an email or ticket.

## Reading the report

```text
Run Summary       when, what was looked for, how many servers, and how
                  many of each status
Package Summary   ONE line per server and word, however many packages
                  match it (all the python3-... packages: one line):
                    Server  Search  Found  Latest available  Status
                  Found = how many installed packages match.
                  Latest available:
                    Update available (N)  N of them have a newer version
                    Up to date            none of them has
                    N/A - Not installed   nothing installed matches,
                                          so nothing to compare
Updates Available only the packages with a newer version: server,
                  package, installed version -> latest version.
                  (Not there when nothing has an update.)
Server pages      one per server: its system, then EVERY package found,
                  grouped by the word that found it. Each group starts
                  with a heading line, e.g.
                    python: 97 packages found, all up to date
                    kernel: 5 packages found, 5 with an update available
                    java: nothing installed
                  In the web page and PDF the heading is coloured:
                    green  all up to date, or nothing installed
                    red    at least one package has an update available
                           (or the server could not be checked)
                    amber  some installed packages are in no repository
                  (the text report has no colour: read the words).
                  Under each heading: every package, every installed
                  version (a server can have several kernels), the
                  newest available, and any errors
```

The status of a line (on a server's page: of each package):

```text
UP TO DATE        installed, and it is the newest available. Nothing to do.
UPDATE AVAILABLE  installed, and a newer version is available: it would
                  be installed by the next patching.
NOT IN REPOS      installed, but no repository the server uses has it
                  (installed by hand, or its repository was removed).
NOT INSTALLED     nothing installed has the word in its name (the line
                  shows the word as *java*). Latest available is "N/A - Not installed":
                  there is nothing installed to compare.
NOT FOUND         nothing installed and nothing in the repositories.
                  Check the spelling (names differ: RHEL "httpd" is
                  Ubuntu "apache2").
UNREACHABLE       could not log in. See WHEN SOMETHING GOES WRONG.
FAILED            logged in, but the look-up did not work: the server's
                  page says why.
```

"(+2)" after an installed version (Updates Available): 2 more versions
are installed (usual for kernels). The server's page lists them all.

## When something goes wrong

```text
UNREACHABLE  "Could not resolve hostname"
    The name is not in DNS. Add  ip=<address>  on its line in the
    inventory.

UNREACHABLE  "Host key verification failed"
    You have never logged in to it by that name or address. Log in once
    by hand and answer  yes :   ssh <the name or address>

UNREACHABLE  "Permission denied"
    Your key is not on that server yet:   ssh-copy-id <server>

Notes  "could not refresh the package lists"
    The server cannot reach its repositories (network, proxy, or RHEL
    subscription). "Latest available" is then from its older lists.

"Missing sudo password" / "incorrect sudo password"
    Run again and type the right password at  BECOME password: , or add
    --no-refresh (no sudo needed).

Email: WARNING: NOT sent
    This machine cannot send mail (no sendmail, or it is not set up).
    The report is still saved, and so is the email, as a .eml file next
    to it: open it in a mail program, or send it later with
        /usr/sbin/sendmail -t -oi < THE-FILE.eml
```

The run log (everything Ansible did) is in the report folder:
pkg-version-check-<date-time>.log

## Options, settings and files

pkg-version-check.sh [options] WORD [WORD...]

```text
--exact        only packages with exactly these names
-i FILE        the list of servers (default: input/inventory.ini)
-l NAMES       only these servers, e.g. -l app01,db01
-o DIR         put the report folder here (default: where you are)
--email ADDR   email the report to ADDR
--no-email     do not email it (even if pkg_email_to is set)
--no-refresh   do not refresh package lists first (no sudo; "latest"
               may be a day or two old)
-y             ask nothing (for cron); sudo must then need no password
-K             with -y: ask the sudo password anyway
--check        only check this machine has what the tool needs
-h             help
```

Exit status: 0 = every server answered; not 0 = some were UNREACHABLE
or FAILED (the report is still written).

```text
Settings: settings/settings.yml (each one is explained there):
  pkg_customer_name      "Prepared for" on the reports, and in the email
  pkg_email_to           email every report here ("" = no)
  pkg_email_cc           and a copy to these
  pkg_email_from, pkg_email_from_name, pkg_sendmail_program
  pkg_match              contains (default) or exact
  pkg_report_details     false = only the summary (short, for many servers)
  pkg_refresh_metadata   same as --no-refresh when false
  pkg_ssh_timeout_seconds
```

Files, in the tool's folder:

```text
pkg-version-check.sh   the one script you run
README.md              what this is, in short
usage.txt              this guide
```

Two folders hold what you edit:

```text
input/                 your servers:
  inventory.ini        the list of servers      <- you edit this
settings/              how the tool behaves:
  settings.yml         all settings             <- you may edit
                       (keep the customer name and email
                       addresses empty in git)
```

The other folders (no need to touch them):

```text
    ansible/               the playbook (pkg-version-check.yml),
                           ansible.cfg, templates/ (the reports),
                           group_vars/all.yml (a link to
                           settings/settings.yml)
    lib/                   helper programs: pkg-query.sh (runs on
                           each server, read-only), make-pdf.py (the
                           PDF), send-report.sh (the email)
    docs/                  USAGE.md (this guide, formatted) and
                           requirements.txt (what is needed)
    tools/                 for whoever maintains the tool:
                           usage-to-md.py (makes docs/USAGE.md
                           from usage.txt)

Reports: <where you are>/<YYYY-MM-DD>-pkg-version-check/
           pkg-version-check-<word(s)>-<YYYYMMDD-HHMMSS>.txt / .html / .pdf
           pkg-version-check-<word(s)>-<YYYYMMDD-HHMMSS>.eml   (when emailed)
           pkg-version-check-<YYYYMMDD-HHMMSS>.log
Never inside the tool's folder: from there (the usual way) they go to
~/pkg-version-check-reports/.
```
