# Pkg-version-validate: how to use it

<!-- Made from usage.txt by tools/usage-to-md.py: edit usage.txt instead. -->

New here? Read WHAT THIS TOOL DOES and WORDS YOU WILL SEE, then do
PREPARE (steps 1 to 3) once. Then do STEP 4.

```text
WHAT THIS TOOL DOES
WORDS YOU WILL SEE
PREPARE: steps 1 to 3 (do once)
STEP 4: THE PACKAGE REPORT (every time)
READING THE REPORT
WHEN SOMETHING GOES WRONG
OPTIONS, SETTINGS AND FILES
```

### The steps, in order: one script each (the number is the order)

```text
Prepare, once (the same steps in all three tools: kernel-report,
pkg-version-validate and snap-patch-reboot-validate):
  1-requirements.sh          check / install what this machine needs
  2-test-ssh.sh              test SSH to your servers
  3-test-email.sh            test email
Step 4, this tool's own (see STEP 4: THE PACKAGE REPORT):
  4a-report-packages.sh      the package report (changes nothing)
```

Every script shows where you are (PROCEDURE STEP 2 OF 4, ... STEP 4a
OF 4) and ends with a NEXT line that says exactly what to type next.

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
               You do not need to know it: 4a-report-packages.sh runs it
```

## Prepare: steps 1 to 3 (do once)

Do steps 1 to 3 once, in order, on the machine you run the tool on
(the Ansible host). They are the same in all three tools
(kernel-report, pkg-version-validate and snap-patch-reboot-validate).
Every script ends with a NEXT line: it says what to type next. A line
says [MISS] or [FAIL]? Read it: it says what to do. WHEN SOMETHING GOES
WRONG has more help.

Lines that start with "$" are commands: type them without the "$".

### Before you start: Get the tool (from git)

```text
Ask whoever looks after the tool for the repository address
(it ends in .git), then:

$ cd ~
$ git clone <the repository address>
$ cd ansible/pkg-version-validate
$ ls

You should see:  1-requirements.sh  2-test-ssh.sh  3-test-email.sh
                 4a-report-packages.sh
                 usage.txt  input  settings  (and more)

(git clone asks for a login, or says "Permission denied"? Ask
whoever looks after the tool to give you access to the repository.)

This folder is "the tool's folder": every command in this guide
is typed there. It can be anywhere; to go back to it later:
$ cd ~/ansible/pkg-version-validate

Your own files are not in git, so a git pull never changes them:
input/inventory.ini and input/request.json are made (from the
.example files next to them) the first time you run a step.

Already have it? Get the newest version:
$ git pull
```

### Step 1: Check this machine: ./1-requirements.sh

```text
$ ./1-requirements.sh

It checks everything this machine needs, one line each:
    [ OK ]  present
    [MISS]  missing - must be fixed
    [WARN]  missing but optional, or advice
It is normal to see [MISS] lines the first time. Then type:

$ ./1-requirements.sh --install

It first checks it can download (this can take up to 2 minutes),
then shows what it will install and asks first: type  y  and Enter.
It uses sudo, so it may ask for YOUR password.

You should see:  All requirements present.
(Everything the tool needs is listed in docs/requirements.txt.)
```

### Step 2: Test SSH to your servers: ./2-test-ssh.sh

```text
The tool logs in to the servers with an SSH key, not a password.

$ ./2-test-ssh.sh

It does three things, and asks before each:
  - No SSH key yet? It makes one. At the "passphrase" questions
    just press Enter (twice).
  - No servers listed yet? It asks what you would like to do:
        1  Open input/inventory.ini (in vi) and type the servers in
        2  Show me how to set the list in settings/settings.yml:
           it shows the line (pkg_inventory_file) and the
           command that opens the file there
        3  I have a list (.ini) already: paste where it is. It
           shows the servers in it, then asks whether to save it
           in settings/settings.yml (then every step uses it, and
           you never need -i)
        3 is the default: Enter alone, or anything but 1 or 2, does 3.
    For 1: it opens the list in the vi editor. Type your servers'
    names, one per line:

        app01.example.com
        db01.example.com

    In vi: press  i  to type; when done press  Esc  then type
    :wq  and Enter (save and quit).
    A server whose name is not in DNS gets its address too:
        db02.example.com  ip=192.168.1.20
    To show what a server is for (its Purpose, in the report),
    type it after a # at the end of its line:
        db03.example.com   # Payroll database
  - It logs in to each server with your key. Where that does not
    work yet it asks "Copy your key ...?": type  y . It then asks
    that server's password, one last time. The very first time
    it also asks "Are you sure you want to continue
    connecting?": type  yes

You should see one  [ OK ] ... works  line per server.
Added servers later? Do step 2 again: it only does what is
missing.

Another list of servers, for one time only? Give it with -i:

$ ./2-test-ssh.sh -i ~/lists/web-servers.ini

The NEXT lines keep it for you: they say  -i ~/lists/web-servers.ini
for step 3 and step 4 too. (Without -i, every step uses the list
set in settings/settings.yml, pkg_inventory_file; "" there means
input/inventory.ini.)
```

### Step 3: Test email: ./3-test-email.sh

```text
The report is emailed with this machine's sendmail. This tool does
not set email up: either it already works here, or there is none.

$ ./3-test-email.sh

- Email here: it asks for your address and sends a test email.
  Look in your inbox (and spam folder), then answer the question
  "Did the test email arrive?"   y  or  n
  If you answer y, the address is saved (in input/email.txt): from
  then on, every report is emailed there. To change it, do this step
  again; for one run only, type --email ADDR (or --no-email).
- No email here (or the test did not arrive): that is fine. Each
  report is still written (in its folder). For email, ask your
  Linux or mail team to make sendmail work on this machine, then
  do this step again.
```

### Optional: The customer's name, a ticket, a copy of the email

```text
In settings/settings.yml (for every run):

    pkg_customer_name: "Acme Corp"           on top of every report
    pkg_email_cc: ["team@example.com"]       a copy of every email
    pkg_send_email: false                    no email for a while
                                             (--email ADDR still sends)

In input/request.json (for the next runs; change it when they change):

    "ticket": "CHG-12345"                    on the report, and in
                                             the email subject
    "cc": ["boss@example.com"]               a copy of the email

Leave a value as "" (or []) to leave it out. Then check again:
    ./1-requirements.sh
```

## Step 4: the package report (every time)

### Step 4a: The package report: ./4a-report-packages.sh (changes nothing on the servers)

It first checks this machine (the quick checks of steps 1 to 3), then shows
what it is about to do.

In the tool's folder, type the tool and the word to look for (the
reports go to ~/pkg-version-validate-reports/):

```text
$ ./4a-report-packages.sh java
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
$ ./4a-report-packages.sh java jdk python php
$ ./4a-report-packages.sh java,jdk,python,php
```

Exactly these package names only (not "contains"):

```text
$ ./4a-report-packages.sh --exact openssl httpd
```

Only some servers:

```text
$ ./4a-report-packages.sh -l app01.example.com,db01.example.com java
```

Email the report as well:

```text
$ ./4a-report-packages.sh java --email you@example.com
```

At the end it prints where the report is, and the line to type to read
it, e.g.:

```text
NEXT, to read the report, type:   less -S ~/pkg-version-validate-reports/2026-12-18-pkg-version-validate/pkg-version-validate-java-20261218-095522.txt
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
                  Server = its short name (web01, not web01.example.com).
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
                  newest available, and any errors.
                  "Latest available" is what an update (dnf update /
                  apt upgrade) would leave: the newer version if there
                  is one, else the installed one. (A repository that
                  has only an older version - e.g. AppStream's php 8.1
                  under a php 8.2 from Remi - is not an update.)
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

"another pkg-version-validate run is already in progress"
    Only one run at a time: wait for the other run to finish (it ends
    by itself), then type the same command again.

"no server ... matches -l ..."
    The names after -l must be written exactly as in
    input/inventory.ini (the full name, e.g. rhel01.example.com, not
    rhel01). The message lists the first names there.

Email: WARNING: NOT sent
    This machine cannot send mail (no sendmail, or it is not set up).
    The report is still saved, and so is the email, as a .eml file next
    to it: open it in a mail program, or send it later with
        /usr/sbin/sendmail -t -oi < THE-FILE.eml
```

The run log (everything Ansible did) is in the report folder:
pkg-version-validate-<date-time>.log

## Options, settings and files

2-test-ssh.sh and 3-test-email.sh [options]

```text
-i FILE        the list of servers (default: pkg_inventory_file,
               else input/inventory.ini)
-h             help
```

4a-report-packages.sh [options] WORD [WORD...]

```text
--exact        only packages with exactly these names
-i FILE        the list of servers (default: pkg_inventory_file,
               else input/inventory.ini)
-l NAMES       only these servers, e.g. -l app01.example.com,db01.example.com
-o DIR         put the report folder here (default: where you are)
-r FILE        the request file: ticket, cc (default:
               input/request.json)
--email ADDR   email the report to ADDR (default: the address
               step 3 tested, input/email.txt)
--no-email     write the report, but do not email it
--no-refresh   do not refresh package lists first (no sudo; "latest"
               may be a day or two old)
-y             ask nothing (for cron); sudo must then need no password
-K             with -y: ask the sudo password anyway
--check        only check this machine (the same as ./1-requirements.sh)
-h             help
```

Exit status: 0 = every server answered; not 0 = some were UNREACHABLE
or FAILED (the report is still written).

```text
Settings: settings/settings.yml (each one is explained there):
  pkg_customer_name      "Prepared for" on the reports, and in the email
  pkg_send_email         false = no email (--email ADDR still sends)
  pkg_email_cc           always a copy to these
  pkg_email_from, pkg_email_from_name, pkg_sendmail_program
  pkg_match              contains (default) or exact
  pkg_report_details     false = only the summary (short, for many servers)
  pkg_refresh_metadata   same as --no-refresh when false
  pkg_ssh_timeout_seconds
```

The tool's folder. On top: only what you type or edit.

```text
1-requirements.sh          step 1: check / install what this machine needs
2-test-ssh.sh              step 2: test SSH to your servers
3-test-email.sh            step 3: test email
4a-report-packages.sh      step 4a: the package report
README.md                  what this is, in short
usage.txt                  this guide
```

Two folders hold what you edit:

```text
input/                     what each run works on:
  inventory.ini            your servers             <- you edit this
  request.json             optional: ticket, cc (see
                           OPTIONAL in PREPARE)     <- you may edit
  email.txt                the address step 3 tested (made by step 3)
settings/                  how the tool behaves:
  settings.yml             all settings             <- you may edit
                           (keep the customer name and email
                           addresses empty in git)
```

The other folders (no need to touch them):

```text
    checks/                the single checks the steps run, e.g.
                           checks/2b-ssh-login.sh (each can run alone)
    ansible/               the playbook (pkg-version-validate.yml),
                           ansible.cfg, templates/ (the reports),
                           group_vars/all.yml (a link to
                           settings/settings.yml)
    lib/                   helper programs: pkg-query.sh (runs on
                           each server, read-only), make-pdf.py (the
                           PDF), send-report.sh (the email),
                           procedure.sh and checks-lib.sh (shared by
                           the steps)
    docs/                  USAGE.md (this guide, formatted) and
                           requirements.txt (what is needed)
    tools/                 for whoever maintains the tool:
                           usage-to-md.py (makes docs/USAGE.md
                           from usage.txt)

Reports: <where you are>/<YYYY-MM-DD>-pkg-version-validate/
           pkg-version-validate-<word(s)>-<YYYYMMDD-HHMMSS>.txt / .html / .pdf
           pkg-version-validate-<word(s)>-<YYYYMMDD-HHMMSS>.eml   (when emailed)
           (with --exact: pkg-version-validate-exact-<word(s)>-...)
           pkg-version-validate-<YYYYMMDD-HHMMSS>.log
Never inside the tool's folder: from there (the usual way) they go to
~/pkg-version-validate-reports/.
```
