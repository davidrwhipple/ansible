# Kernel-report: how to use it

<!-- Made from usage.txt by tools/usage-to-md.py: edit usage.txt instead. -->

New here? Read WHAT THIS TOOL DOES and WORDS YOU WILL SEE, then do
SETUP (steps 1 to 3) once. After that, RUNNING IT (step 4) is all you
need each time.

```text
WHAT THIS TOOL DOES
WORDS YOU WILL SEE
SETUP: steps 1 to 3 (do once)
RUNNING IT: step 4 (every time)
READING THE REPORT
WHEN SOMETHING GOES WRONG
OPTIONS, SETTINGS AND FILES
```

### The 4 steps, in order: one script each (the number is the order)

```text
Once, to set up (see SETUP):
  1-requirements.sh    check / install what this machine needs
  2-test-ssh.sh        test SSH to your servers
  3-test-email.sh      test email
Every time (see RUNNING IT):
  4-run.sh             the run: the kernel report (changes nothing)
```

Every script shows where you are (PROCEDURE STEP n OF 4) and ends
with a NEXT line that says exactly what to type next.

## What this tool does

For every server in your list it finds:

```text
- the last 3 kernel updates (newest first), and when each one was
  installed
- the last time the server was rebooted
- the kernel the server is running now
- the last time updates were applied (dnf on RHEL, apt on Ubuntu)
- RHEL only: whether the kernel is locked (held back from updates)
- the newest kernel the repositories offer (dnf / apt), and whether
  it is installed yet
```

and writes ONE report covering every server: text, web page (HTML) and
PDF. It can email it.

It changes NOTHING on the servers, and it needs no sudo password.

Works on RHEL 8, 9, 10 (and Rocky, AlmaLinux, Oracle Linux, CentOS
Stream) and Ubuntu.

## Words you will see

```text
kernel         the core of the operating system. A new kernel is only
               used after a reboot.
running kernel the kernel in use right now (the same as  uname -r )
locked         the kernel is held back: updates will not install a new
               one (dnf versionlock, or an exclude= line)
inventory      a text file listing the servers
Ansible host   the Linux machine you run this tool FROM
Ansible        the program that logs in to the servers and asks them.
               You do not need to know it: 4-run.sh runs it
```

## Setup: steps 1 to 3 (do once)

Do steps 1 to 3 once, in order, on the machine you run the tool on
(the Ansible host). Every script ends with a NEXT line: it says what
to type next. A line says [MISS] or [FAIL]? Read it: it says what to
do. WHEN SOMETHING GOES WRONG has more help.

Lines that start with "$" are commands: type them without the "$".

### Before you start: Get the tool (from git)

```text
Ask whoever looks after the tool for the repository address
(it ends in .git), then:

$ cd ~
$ git clone <the repository address>
$ cd ansible/kernel-report
$ ls

You should see:  1-requirements.sh  2-test-ssh.sh
                 3-test-email.sh  4-run.sh
                 usage.txt  input  settings  (and more)

(git clone asks for a login, or says "Permission denied"? Ask
whoever looks after the tool to give you access to the repository.)

This folder is "the tool's folder": every command in this guide
is typed there. It can be anywhere; to go back to it later:
$ cd ~/ansible/kernel-report

Your own list of servers is not in git, so a git pull never
changes it: input/inventory.ini is made (from
input/inventory.example.ini) the first time you run the tool.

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
Any [MISS] lines? Then type:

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
  - No servers listed yet? It opens the list (input/inventory.ini) in
    the vi editor. Type your servers' names, one per line, RHEL
    and Ubuntu mixed (each server's OS is checked first):

        rhel01.example.com
        ubuntu01.example.com

    In vi: press  i  to type; when done press  Esc  then type
    :wq  and Enter (save and quit).
    A server whose name is not in DNS gets its address too:
        rhel02.example.com  ip=192.168.1.20
  - It logs in to each server with your key. Where that does not
    work yet it asks "Copy your key ...?": type  y . It then asks
    that server's password, one last time. The very first time
    it also asks "Are you sure you want to continue
    connecting?": type  yes

You should see one  [ OK ] ... works  line per server.
Added servers later? Do step 2 again: it only does what is
missing.
```

### Step 3: Test email: ./3-test-email.sh

```text
The report is emailed with this machine's sendmail. This tool does
not set email up: either it already works here, or there is none.

$ ./3-test-email.sh

- Email here: it asks for your address and sends a test email.
  Look in your inbox (and spam folder), then answer the question
  "Did the test email arrive?"   y  or  n
- No email here (or the test did not arrive): that is fine. Each
  email is then saved as a file (.eml) next to the report. For
  email, ask your Linux or mail team to make sendmail work on this
  machine, then do this step again.
```

### Optional: The customer's name, and email every report

```text
In settings/settings.yml:

    kernel_customer_name:  "Acme Corp"          on top of every report
    kernel_email_to:       "ops@example.com"    email every report there

To stop all email for a while, without losing the address:
    kernel_send_email: false     (--email ADDR still sends)

Then check again:   ./1-requirements.sh
```

## Running it: step 4 (every time)

### Step 4: The run: ./4-run.sh (changes nothing on the servers)

It first checks this machine (the quick checks of step 1), then shows
what it is about to do. It asks nothing.

In the tool's folder, type (the reports go to ~/kernel-report-reports/):

```text
$ ./4-run.sh
```

Only the RHEL servers, or only the Ubuntu servers:

```text
$ ./4-run.sh --rhel
$ ./4-run.sh --ubuntu
```

Only some servers:

```text
$ ./4-run.sh -l rhel01.example.com,rhel02.example.com
```

Email the report as well:

```text
$ ./4-run.sh --email you@example.com
```

At the end it prints where the report is, and the line to type to read
it, e.g.:

```text
NEXT, to read the report, type:   less -S ~/kernel-report-reports/2026-12-18-kernel-report/kernel-report-all-20261218-095522.txt
```

(In less: space = next page, q = quit. The table is wide: press the
right arrow key to see more of it.) The .html and .pdf files are in the
same folder: open them in a web browser / PDF reader, or attach them to
an email or ticket.

## Reading the report

The text, web page and PDF reports have the same parts:

```text
Run Summary      when it ran (date, start, finish, how long), the time
                 zone of every date and time, which systems, how many
                 servers, and the Result: how many OK, FAILED and
                 UNREACHABLE
Server Summary   ONE line per server, newest "last OS update" first:
                   #                   1, 2, 3 ...
                   Host                the server
                   OS                  e.g. RedHat 8.10, Ubuntu 24.04
                   Last reboot         when it was last started
                   Last OS update      when updates were last applied
                   Last kernel update  when the newest kernel was installed
                   Kernel locked       yes / no (n/a on Ubuntu)
                   Running kernel      the kernel in use now
                   Latest kernel available
                                       installed = no newer kernel waiting;
                                       NEWER: x = the next update installs
                                       kernel x; unknown = see below
SERVER n OF N    one part per server, with its status (OK, FAILED or
                 UNREACHABLE):
                   1. Server Details   the same, plus how the last update
                                       was run, and why the kernel is
                                       locked (if it is)
                   2. Last 3 Kernel Updates (newest first), with the date
                                       each was installed
```

Things to look for:

```text
Latest kernel available  NEWER: ...
    The repositories have a newer kernel than the server has: the next
    update installs it (then a reboot runs it).
Package lists  (in 1. Server Details)
    The newest kernel is looked up in the package lists the server
    already has, without sudo: it is only as new as their last refresh
    (dnf makecache / apt update, or any dnf / apt run). Old date? On
    that server:   sudo dnf makecache    or    sudo apt update

Last kernel update is AFTER Last reboot
    A new kernel is installed but not in use yet: the server needs a
    reboot to run it.
Kernel locked  yes
    Updates will not install a new kernel. 1. Server Details says why
    (versionlock, or the file with the exclude= line).
FAILED or UNREACHABLE
    The server could not be checked: its part of the report says why.
    See WHEN SOMETHING GOES WRONG.
```

## When something goes wrong

```text
FAILED, and the log says "Could not resolve hostname"
    The name is not in DNS. Add  ip=<address>  on its line in the
    inventory.

FAILED, and the log says "Host key verification failed"
    You have never logged in to it by that name or address. Log in once
    by hand and answer  yes :   ssh <the name or address>

FAILED, and the log says "Permission denied"
    Your key is not on that server yet:   ssh-copy-id <server>

FAILED, and the log says "Unsupported OS"
    The server runs neither RHEL (or a rebuild) nor Ubuntu: take it
    out of input/inventory.ini.

"no servers selected"
    input/inventory.ini has no servers (or none match --limit). See
    SETUP, step 2.

"another kernel-report run is already in progress"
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

PDF: not made
    The text and web page reports are still complete. The message
    after "PDF: not made" says why.

"No report was written"
    No server could be checked at all (so nothing is emailed either).
    Read the log it names.
```

The run log (everything Ansible did) is in the report folder:
kernel-report-<date-time>.log . To find an error in it, type:

```text
$ grep -i -A3 'fatal\|unreachable' <the log file>
```

## Options, settings and files

4-run.sh [options]

```text
--rhel         only the RHEL servers (each server's OS is checked)
--ubuntu       only the Ubuntu servers
-i FILE        the list of servers (default: input/inventory.ini)
-l NAMES       only these servers, e.g. -l rhel01.example.com,ubuntu01.example.com
-o DIR         put the report folder here (default: where you are;
               from the tool's folder: ~/kernel-report-reports/)
--email ADDR   email the report to ADDR
--no-email     do not email it (even if kernel_email_to is set)
-y             ask nothing (for cron): stop if this machine misses
               something, instead of offering to install it
--check        only check this machine (the same as ./1-requirements.sh)
-h             help
-- ...         anything after  --  goes to ansible-playbook, e.g.
               -- -e kernel_tz=Europe/London
```

Exit status: 0 = every server answered; not 0 = some FAILED (the report
is still written).

```text
Settings: settings/settings.yml (each one is explained there):
  kernel_tz              the time zone of every date and time in the
                         report (default: this machine's)
  kernel_customer_name   "Prepared for" on the reports, and in the email
  kernel_email_to        email every report here ("" = no)
  kernel_email_cc        and a copy to these
  kernel_email_from, kernel_email_from_name, kernel_sendmail_program
```

Files, in the tool's folder:

```text
1-requirements.sh      step 1: checks / installs what this machine needs
2-test-ssh.sh          step 2: your SSH key works on every server
3-test-email.sh        step 3: sends a test email
4-run.sh               step 4: the run (the report)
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
    checks/                the single checks the steps run, e.g.
                           checks/2b-ssh-login.sh (each can run alone)
    ansible/               the playbook (kernel_report.yml), the
                           report step (tasks/report.yml), templates/
                           (the reports), ansible.cfg,
                           group_vars/all.yml (a link to
                           settings/settings.yml)
    lib/                   helper programs: make-pdf.py (the PDF),
                           send-report.sh (the email), procedure.sh
                           and checks-lib.sh (shared by the steps)
    docs/                  USAGE.md (this guide, formatted) and
                           requirements.txt (what is needed)
    tools/                 for whoever maintains the tool:
                           usage-to-md.py (makes docs/USAGE.md
                           from usage.txt)

Reports: <where you are>/<YYYY-MM-DD>-kernel-report/
           kernel-report-<all|rhel|ubuntu>-<YYYYMMDD-HHMMSS>.txt / .html / .pdf
           kernel-report-<all|rhel|ubuntu>-<YYYYMMDD-HHMMSS>.eml   (when emailed)
           kernel-report-<YYYYMMDD-HHMMSS>.log
Never inside the tool's folder: from there (the usual way) they go to
~/kernel-report-reports/.
```
