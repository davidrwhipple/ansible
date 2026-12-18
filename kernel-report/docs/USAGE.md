# Kernel-report: how to use it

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

For every server in your list it finds:

```text
- the last 3 kernel updates (newest first), and when each one was
  installed
- the last time the server was rebooted
- the kernel the server is running now
- the last time updates were applied (dnf on RHEL, apt on Ubuntu)
- RHEL only: whether the kernel is locked (held back from updates)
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
               You do not need to know it: kernel-report.sh runs it
```

## Setup (do once)

Lines that start with "$" are commands: type them without the "$".

### Before you start: Get the tool (from git)

```text
Ask whoever looks after the tool for the repository address
(it ends in .git), then:

$ cd ~
$ git clone <the repository address>
$ cd ansible/kernel-report
$ ls

You should see:  kernel-report.sh  usage.txt  input  settings  (and more)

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

1. Check this machine has what the tool needs:

```text
   $ ./kernel-report.sh --check

Every line should say [ OK ]. A [MISS] line says how to fix it.
(Everything the tool needs is listed in docs/requirements.txt.)
```

2. Your SSH key must let you log in to every server. Test one:

```text
      $ ssh rhel01.example.com

   You should get in WITHOUT a password. Type  exit  to come back.
   If it asks for a password, copy your key there once:

      $ ssh-copy-id rhel01.example.com

3. List your servers, one per line, in  input/inventory.ini  (it is
   yours: git ignores it; step 1 made it from inventory.example.ini).
   RHEL servers go under [rhel_hosts], Ubuntu servers under
   [ubuntu_hosts]:

      $ vi input/inventory.ini

   In vi: press  i  to type; when done press  Esc  then type  :wq  and
   Enter. It should then look like this:

      [rhel_hosts]
      rhel01.example.com
      rhel02.example.com

      [ubuntu_hosts]
      ubuntu01.example.com

   A server whose name is not in DNS gets its address too:

      rhel02.example.com  ip=192.168.1.20
```

4. Optional, in settings/settings.yml:

```text
   report_customer_name: "Acme Corp"     on top of every report
   report_email_to: "ops@example.com"    email every report there

Then check again:   ./kernel-report.sh --check
```

## Running it

In the tool's folder, type (the reports go to ~/kernel-report-reports/):

```text
$ ./kernel-report.sh
```

You see what it is about to do, then it runs. Nothing is asked.

Only the RHEL servers, or only the Ubuntu servers:

```text
$ ./kernel-report.sh --rhel
$ ./kernel-report.sh --ubuntu
```

Only some servers:

```text
$ ./kernel-report.sh -l rhel01,rhel02
```

Email the report as well:

```text
$ ./kernel-report.sh --email you@example.com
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
The top          when it was made, the time zone of every date and
                 time, how many servers were checked and how many FAILED
SUMMARY          ONE line per server, newest "last OS update" first:
                   SERVER COUNT   1, 2, 3 ...
                   HOST           the server
                   OS             e.g. RedHat 8.10, Ubuntu 24.04
                   LAST REBOOT    when it was last started
                   LAST OS UPDATE when updates were last applied
                   LAST KERNEL UPDATE  when the newest kernel was installed
                   KERNEL LOCKED  yes / no (n/a on Ubuntu)
                   RUNNING KERNEL the kernel in use now
DETAILS          one part per server: the same, plus the last 3 kernels
                 with the date each was installed, and how the last
                 update was run
```

Things to look for:

```text
LAST KERNEL UPDATE is AFTER LAST REBOOT
    A new kernel is installed but not in use yet: the server needs a
    reboot to run it.
KERNEL LOCKED  yes
    Updates will not install a new kernel. DETAILS says why
    (versionlock, or the file with the exclude= line).
FAILED
    The server could not be checked. See WHEN SOMETHING GOES WRONG.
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

FAILED, and the log says "This playbook is for RHEL only" (or Ubuntu)
    The server is under the wrong heading in the inventory: move it
    under [rhel_hosts] or [ubuntu_hosts].

"no servers selected"
    input/inventory.ini has no servers (or none under the heading you
    asked for with --rhel / --ubuntu). See SETUP, step 3.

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

kernel-report.sh [options]

```text
--rhel         only the servers under [rhel_hosts]
--ubuntu       only the servers under [ubuntu_hosts]
-i FILE        the list of servers (default: input/inventory.ini)
-l NAMES       only these servers, e.g. -l rhel01,ubuntu01
-o DIR         put the report folder here (default: where you are;
               from the tool's folder: ~/kernel-report-reports/)
--email ADDR   email the report to ADDR
--no-email     do not email it (even if report_email_to is set)
--check        only check this machine has what the tool needs
-h             help
-- ...         anything after  --  goes to ansible-playbook, e.g.
               -- -e report_tz=Europe/London
```

Exit status: 0 = every server answered; not 0 = some FAILED (the report
is still written).

```text
Settings: settings/settings.yml (each one is explained there):
  report_tz              the time zone of every date and time in the
                         report (default: this machine's)
  report_customer_name   "Prepared for" on the reports, and in the email
  report_email_to        email every report here ("" = no)
  report_email_cc        and a copy to these
  report_email_from, report_email_from_name, report_sendmail_program
```

Files, in the tool's folder:

```text
kernel-report.sh       the one script you run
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
    ansible/               the playbooks (kernel_report.yml for every
                           system, kernel_report_rhel.yml,
                           kernel_report_ubuntu.yml), the report step
                           they share (tasks/report.yml), templates/
                           (the reports), ansible.cfg,
                           group_vars/all.yml (a link to
                           settings/settings.yml)
    lib/                   helper programs: make-pdf.py (the PDF),
                           send-report.sh (the email)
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
