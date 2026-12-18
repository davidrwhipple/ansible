# snap-patch-reboot-check

Installs updates on Linux servers that run as VMware VMs, safely and one
server at a time:

- a. check the server
- b. find its VM in vCenter
- c. check disk space
- d. take a **snapshot** of the VM (a save point to go back to)
- e. install the updates
- f. reboot
- g. check the server again

It stops after every step and asks before going on. At the end it emails a
report (PDF, web page and text).

Works with RHEL 8/9/10 (and Rocky, AlmaLinux, Oracle Linux, CentOS Stream)
and Ubuntu 20/22/24/26.

## Start here

Seven steps, one script each. The number in the name is the order:

| Step | Script | What it does | When |
|---|---|---|---|
| 1 | `./1-requirements.sh` | check / install what this machine needs | once |
| 2 | `./2-setup-vcenter.sh` | connect to vCenter | once |
| 3 | `./3-test-ssh.sh` | test SSH: your key logs in to every server listed | once |
| 4 | `./4-test-email.sh` | send a test email (email is used if this machine has it) | once |
| 5 | `./5-check-servers.sh` | check every server (changes nothing) | once |
| 6 | `6-dry-run.sh` | practice run (changes nothing) | every time |
| 7 | `7-run.sh` | the real run: snapshot, update, reboot, check | every time |

Every script shows where you are (**PROCEDURE STEP n OF 7**) and ends with a
**NEXT** line that says exactly what to type next. Each check a step makes is
also its own small script in `checks/` (e.g. `checks/5c-vm.sh`), which you
can run alone.

Every time you patch, in the tool's folder (reports go to
`~/snap-patch-reboot-check-reports/`):

```text
$ ./6-dry-run.sh     # practice: changes nothing
$ ./7-run.sh         # the real run
```

The full guide, step by step: **usage.txt** (or **docs/USAGE.md**, the same guide,
formatted). You do not need to know Ansible: the scripts run it for you.

## What is where

On top: the 7 step scripts, `README.md` and `usage.txt` (the guide).

What you edit is in two folders:

- `input/`: what each run works on.
  - `inventory.ini`: your servers
  - `request.json`: optional report extras (cc, ticket, reason)
- `settings/settings.yml`: how the tool behaves (all settings)

The rest is in folders you do not need to touch: `checks/` (the single
checks), `docs/`, `lib/` (helper programs), `ansible/` (the playbook, its
tasks and the report templates) and `tools/` (for maintainers).

## The customer's name on the reports

Set it once in `settings/settings.yml`:

```text
patch_customer_name: "Acme Corp"
```

It then appears as **Prepared for: Acme Corp** at the top of every report
(text, web page and PDF), in the web page and PDF headers and the PDF page
footer, and in the email subject. Leave it `""` for no name. See usage.txt,
"SETUP" ("Optional: put the customer's name on the reports").

## No internet on the Ansible host

`1-requirements.sh --install` downloads govc from GitHub. Without internet,
copy `govc_Linux_x86_64.tar.gz` and `checksums.txt` from
github.com/vmware/govmomi/releases to this machine, then:

```text
$ ./1-requirements.sh --govc govc_Linux_x86_64.tar.gz
```

## Setting it up at another site (customer)

```text
$ git clone <the repository address>
$ cd ansible/snap-patch-reboot-check
```

Then follow usage.txt, "SETUP". The tool runs from wherever it is cloned.
Nothing about a site is in git:

- `input/inventory.ini` and `input/request.json` are yours: git ignores
  them. The first step you run makes them from `input/*.example.*`.
- The vCenter login lives in `~/.config/vcenter/` (made by
  `2-setup-vcenter.sh`), the reports in `~/snap-patch-reboot-check-reports/`.
- Keep `patch_customer_name` in `settings/settings.yml` empty in git.

## vCenter rights

The vCenter account needs read access plus **Create snapshot** on the VMs
(see docs/requirements.txt). Every run
checks this in run step b, dry runs too, and stops a server before any change if
a right is missing.
