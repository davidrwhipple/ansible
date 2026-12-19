# kernel-report

Shows, for every Linux server in a list, **its last 3 kernel updates** (and
when each was installed), **the last reboot**, **the kernel running now**,
**the last time updates were applied**, and (RHEL) **whether the kernel is
locked**. It changes nothing on the servers and needs no sudo. It writes one
report covering every server (text, web page and PDF) in the same
blue-and-white style as pkg-version-validate, and can email it.

Works with RHEL 8/9/10 (and Rocky, AlmaLinux, Oracle Linux, CentOS Stream)
and Ubuntu.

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
| 4a | `./4a-report-kernels.sh` | the kernel report (changes nothing) | every time |

Every script shows where you are (**PROCEDURE STEP 2 OF 4**, ... **STEP 4a OF
4**) and ends with a **NEXT** line that says exactly what to type next. Each
check a step makes is also its own small script in `checks/` (e.g.
`checks/2b-ssh-login.sh`), which you can run alone.

Every time, in the tool's folder (reports go to `~/kernel-report-reports/`):

```text
$ ./4a-report-kernels.sh          # the report (changes nothing)
```

- Only RHEL or only Ubuntu servers: `--rhel` / `--ubuntu`
- Only some servers: `-l web01.example.com,web02.example.com`; another list of servers: `-i FILE`
- Email: every report goes to the address step 3 tested; `--email ADDR` for
  another one, `--no-email` for none

The full guide, step by step: **usage.txt** (or **docs/USAGE.md**, the same guide,
formatted). You do not need to know Ansible: the scripts run it for you.

## What the report says

- **Run Summary**: when it ran and how long it took, the time zone of every
  date and time, how many servers, and how many were OK, FAILED or UNREACHABLE.
- **Server Summary**: one line per server, newest last OS update first:

  ```text
  #  Host                OS           Last reboot           Last OS update        Last kernel update    Kernel locked  Running kernel
  1  rhel01.example.com  RedHat 8.10  2026-12-17 15:20 PST  2026-12-17 15:20 PST  2026-12-16 11:16 PST  no             4.18.0-553.200.1.el8_10.x86_64
  ```

  A last kernel update after the last reboot means the new kernel is not in
  use yet: the server needs a reboot.
  Latest kernel available: would an update (`dnf update` / `apt upgrade`)
  install a newer kernel? `Up to date`, or `Update: <kernel>` (the kernel it
  installs). Host names are shown short (`web01`, not `web01.example.com`).
- **One part per server** (SERVER n OF N, with its status): 1. Server Details
  (also how the last update was run, and why the kernel is locked if it is)
  and 2. Last 3 Kernel Updates, with their install dates.

## What is where

On top: the step scripts, `README.md` and `usage.txt` (the guide).

What you edit is in two folders:

- `input/`: what each run works on.
  - `inventory.ini`: your servers (or your own list: set `kernel_inventory_file`
    in `settings/settings.yml`; step 2 can do it for you)
  - `request.json`: optional: a ticket (on the report), and who gets a
    copy of the email (cc)
- `settings/settings.yml`: how the tool behaves (all settings), and the address
  that passed the email test (`kernel_email_to`, saved by step 3)

The rest is in folders you do not need to touch: `checks/` (the single
checks), `docs/` (`USAGE.md`, `requirements.txt`), `lib/` (helper programs:
`make-pdf.py` and `send-report.sh`, the same as in the other two tools),
`ansible/` (the playbook, its report step and the report templates) and `tools/` (for maintainers).

Reports are never written inside this folder (it is in git): run from here,
they go to `~/kernel-report-reports/`; from another folder, there. Each run makes
`<YYYY-MM-DD>-kernel-report/` holding the report (.txt, .html, .pdf, and
.eml when emailed) and the Ansible log.

## Getting it (from git)

```text
$ git clone <the repository address>
$ cd ansible/kernel-report && ./1-requirements.sh
```

then follow usage.txt, "PREPARE". It runs from wherever it is cloned. Nothing
about a site is in git: `input/inventory.ini` is yours (git ignores it; the
first run makes it from `input/inventory.example.ini`), and the reports go
to `~/kernel-report-reports/`. Keep `kernel_customer_name` and the email
addresses in `settings/settings.yml` empty in git.

## Needs

On this machine (the "Ansible host"): `ansible-playbook` (ansible-core 2.12
or newer), `python3`, an SSH key, and, to email, a working
`/usr/sbin/sendmail`. `./1-requirements.sh` checks them all (and
`--install` installs what is missing).
The full list, with which ansible-core to use for RHEL 8 servers:
**docs/requirements.txt**.
On the servers: SSH with your key, and Python (as for any Ansible). No sudo.
