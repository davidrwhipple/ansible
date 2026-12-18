# kernel-report

Shows, for every Linux server in a list, **its last 3 kernel updates** (and
when each was installed), **the last reboot**, **the kernel running now**,
**the last time updates were applied**, and (RHEL) **whether the kernel is
locked**. It changes nothing on the servers and needs no sudo. It writes one
report covering every server (text, web page and PDF) in the same
blue-and-white style as pkg-version-check, and can email it.

Works with RHEL 8/9/10 (and Rocky, AlmaLinux, Oracle Linux, CentOS Stream)
and Ubuntu.

## Start here

```text
$ cd ~/ansible/kernel-report     # the tool's folder (wherever you cloned it)
$ ./kernel-report.sh --check     # 1. what this machine needs
$ vi input/inventory.ini         # 2. your servers, one per line
$ ./kernel-report.sh             # 3. run it (reports: ~/kernel-report-reports/)
```

- Only RHEL or only Ubuntu servers: `--rhel` / `--ubuntu`
- Only some servers: `-l web01,web02`; another list of servers: `-i FILE`
- Email the report: add `--email you@example.com` (or set `report_email_to` in
  `settings/settings.yml` to always send it)

It ends by saying where the report is and what to type to read it.
The full guide: **usage.txt** (or **docs/USAGE.md**, the same guide, formatted).

## What the report says

- **The top**: when, the time zone of every date and time, how many servers,
  how many FAILED.
- **SUMMARY**: one line per server, newest last-OS-update first:

  ```text
  SERVER COUNT  HOST         OS           LAST REBOOT           LAST OS UPDATE        LAST KERNEL UPDATE    KERNEL LOCKED  RUNNING KERNEL
  1             rhel01       RedHat 8.10  2026-12-17 15:20 PST  2026-12-17 15:20 PST  2026-12-16 11:16 PST  no             4.18.0-553.200.1.el8_10.x86_64
  ```

  A LAST KERNEL UPDATE after the LAST REBOOT means the new kernel is not in
  use yet: the server needs a reboot.
- **DETAILS**: per server, the last 3 kernels with their install dates, how
  the last update was run, and why the kernel is locked (if it is).

## What is where

- `kernel-report.sh`: the one script you run (`--help` for every option)
- `input/inventory.ini`: your servers (git ignores it; made from
  `input/inventory.example.ini` the first time you run the script)
- `settings/settings.yml`: how the tool behaves (customer name, email,
  the report's time zone)
- `ansible/`: the playbooks: `kernel_report.yml` (every system),
  `kernel_report_rhel.yml`, `kernel_report_ubuntu.yml`; the report step they
  share (`tasks/report.yml`), the report templates and `ansible.cfg`
- `lib/make-pdf.py`, `lib/send-report.sh`: draw the PDF, build and send the
  email (the same programs as pkg-version-check and snap-patch-reboot-check)

- `docs/`: `USAGE.md` (the guide, formatted) and `requirements.txt`
- `tools/usage-to-md.py`: makes docs/USAGE.md from usage.txt (edit usage.txt)

What you edit is in two places: `input/` (your servers) and
`settings/settings.yml`. You do not need to touch the rest.

Reports are never written inside this folder (it is in git): run from here,
they go to `~/kernel-report-reports/`; from another folder, there. Each run makes
`<YYYY-MM-DD>-kernel-report/` holding the report (.txt, .html, .pdf, and
.eml when emailed) and the Ansible log.

## Getting it (from git)

```text
$ git clone <the repository address>
$ cd ansible/kernel-report && ./kernel-report.sh --check
```

then follow usage.txt, "SETUP". It runs from wherever it is cloned. Nothing
about a site is in git: `input/inventory.ini` is yours (git ignores it; the
first run makes it from `input/inventory.example.ini`), and the reports go
to `~/kernel-report-reports/`. Keep `report_customer_name` and the email
addresses in `settings/settings.yml` empty in git.

## Needs

On this machine (the "Ansible host"): `ansible-playbook` (ansible-core 2.12
or newer), `python3`, an SSH key, and, to email, a working
`/usr/sbin/sendmail`. `./kernel-report.sh --check` checks them.
The full list, with which ansible-core to use for RHEL 8 servers:
**docs/requirements.txt**.
On the servers: SSH with your key, and Python (as for any Ansible). No sudo.
