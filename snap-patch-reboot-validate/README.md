# snap-patch-reboot-validate

Installs updates on Linux servers that run as VMware VMs, safely and one
server at a time:

- 1. check the server
- 2. find its VM in vCenter
- 3. check disk space
- 4. take a **snapshot** of the VM (a save point to go back to)
- 5. install the updates
- 6. reboot
- 7. validate the server

It stops after every step and asks before going on. At the end it emails a
report (PDF, web page and text).

Works with RHEL 8/9/10 (and Rocky, AlmaLinux, Oracle Linux, CentOS Stream)
and Ubuntu 20/22/24/26.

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
| 4a | `./4a-setup-vcenter.sh` | connect to vCenter | once |
| 4b | `./4b-check-servers.sh` | check every server (changes nothing) | once |
| 4c | `./4c-practice-patching.sh` | practice patching (changes nothing) | every time |
| 4d | `./4d-patch-servers.sh` | patch: snapshot, update, reboot, validate | every time |

Every script shows where you are (**PROCEDURE STEP 2 OF 4**, ... **STEP 4a OF
4**) and ends with a **NEXT** line that says exactly what to type next. Each
check a step makes is also its own small script in `checks/` (e.g.
`checks/4b3-vm.sh`), which you can run alone.

Every time you patch, in the tool's folder (reports go to
`~/snap-patch-reboot-validate-reports/`):

```text
$ ./4c-practice-patching.sh     # practice: changes nothing
$ ./4d-patch-servers.sh         # patch them for real
```

The full guide, step by step: **usage.txt** (or **docs/USAGE.md**, the same guide,
formatted). You do not need to know Ansible: the scripts run it for you.

## What the report says

Each server gets one result:

| Result | Means |
|---|---|
| SUCCESS | everything worked |
| WARNING | it worked, but look at the line marked WARNING (e.g. a nearly full disk, a service that stopped) |
| STOPPED | you stopped it at a question, or it never started |
| FAILED | a part failed; the report says which one and why |

Then one page per server: what each part (1 to 7) did, the snapshot
(and how to roll back to it), free disk space, the updates installed, and
after the reboot: kernel, uptime and only the NEW failed services.
Each run makes `<YYYY-MM-DD>-snap-patch-reboot-validate/` in
`~/snap-patch-reboot-validate-reports/`, holding the report (.txt, .html, .pdf,
and .eml when emailed) and the run log. See usage.txt, "READING THE REPORT".

## What is where

On top: the step scripts, `README.md` and `usage.txt` (the guide).

What you edit is in two folders:

- `input/`: what each run works on.
  - `inventory.ini`: your servers (or your own list: set `snap_inventory_file`
    in `settings/settings.yml`; step 2 can do it for you)
  - `request.json`: optional: a ticket (on the report), and who gets a
    copy of the email (cc)
- `settings/settings.yml`: how the tool behaves (all settings), and the address
  that passed the email test (`snap_email_to`, saved by step 3)

The rest is in folders you do not need to touch: `checks/` (the single
checks), `docs/`, `lib/` (helper programs), `ansible/` (the playbook, its
tasks and the report templates) and `tools/` (for maintainers).

## The customer's name on the reports

Set it once in `settings/settings.yml`:

```text
snap_customer_name: "Acme Corp"
```

It then appears as **Prepared for: Acme Corp** at the top of every report
(text, web page and PDF), in the web page and PDF headers and the PDF page
footer, and in the email subject. Leave it `""` for no name. See usage.txt,
"PREPARE" ("OPTIONAL").

## No internet on the Ansible host

`1-requirements.sh --install` downloads govc from GitHub. Without internet,
copy `govc_Linux_x86_64.tar.gz` and `checksums.txt` from
github.com/vmware/govmomi/releases to this machine, then:

```text
$ ./1-requirements.sh --govc govc_Linux_x86_64.tar.gz
```

## Getting it (from git)

```text
$ git clone <the repository address>
$ cd ansible/snap-patch-reboot-validate && ./1-requirements.sh
```

Then follow usage.txt, "PREPARE". The tool runs from wherever it is cloned.
Nothing about a site is in git:

- `input/inventory.ini` and `input/request.json` are yours: git ignores
  them. The first step you run makes them from `input/*.example.*`.
- The vCenter login lives in `~/.config/vcenter/` (made by
  `4a-setup-vcenter.sh`), the reports in `~/snap-patch-reboot-validate-reports/`.
- Keep `snap_customer_name` in `settings/settings.yml` empty in git.

To get the newest version: `git pull` (it never changes your own files).

## Needs

On this machine (the "Ansible host"): `ansible-playbook` (ansible-core 2.12
or newer), `jq`, `govc`, `python3`, an SSH key, and, to email, a working
`/usr/sbin/sendmail`. `./1-requirements.sh` checks them all (and
`--install` installs what is missing).
On the servers: SSH with your key, Python (as for any Ansible), and sudo.
The full list, with which ansible-core to use for RHEL 8 servers and the
vCenter rights: **docs/requirements.txt**.

## vCenter rights

The vCenter account needs read access plus **Create snapshot** on the VMs
(see docs/requirements.txt). Every run
checks this in part 2, dry runs too, and stops a server before any change if
a right is missing.
