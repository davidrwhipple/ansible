# Snap-patch-reboot-validate: how to use it

<!-- Made from usage.txt by tools/usage-to-md.py: edit usage.txt instead. -->

New here? Read WHAT THIS TOOL DOES and WORDS YOU WILL SEE, then do
PREPARE (steps 1 to 3) once. Then do STEP 4.

```text
WHAT THIS TOOL DOES
WORDS YOU WILL SEE
PREPARE: steps 1 to 3 (do once)
STEP 4: PATCHING (4a and 4b once; 4c and 4d every time)
ANSWERING THE QUESTIONS
READING THE REPORT
UNDOING A PATCH (roll back)
INSIDE A RUN: parts 1 to 7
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
Step 4, this tool's own (see STEP 4: PATCHING):
  4a-setup-vcenter.sh        connect to vCenter
  4b-check-servers.sh        check every server (changes nothing)
  4c-practice-patching.sh    practice patching (changes nothing)
  4d-patch-servers.sh        patch: snapshot, update, reboot, validate
```

Every script shows where you are (PROCEDURE STEP 2 OF 4, ... STEP 4a
OF 4) and ends with a NEXT line that says exactly what to type next.

## What this tool does

It installs updates on Linux servers that run as virtual machines
(VMs) in VMware vCenter. For each server, one at a time, it:

```text
1. checks the server is healthy and reachable
2. finds the server's VM in vCenter
3. checks there is enough disk space for the updates
4. takes a SNAPSHOT of the VM  (a "save point" you can go back to)
5. installs the updates
6. restarts (reboots) the server
7. validates the server is healthy again
```

It stops after each of these, shows you what happened, and asks you
whether to go on. At the end it emails a report (text, web page and
PDF) to the address step 3 tested.

```text
Works on these systems (both the servers and the machine you run it
from):
    RHEL 8, 9, 10 (also Rocky, AlmaLinux, Oracle Linux, CentOS Stream)
    Ubuntu 20, 22, 24, 26
Any other system is refused.
```

## Words you will see

```text
server         a Linux machine to be patched
VM             virtual machine: a server that runs inside VMware
vCenter        VMware's management system; it holds all the VMs
snapshot       a save point of a VM. If an update breaks something,
               the VM can be put back exactly as it was ("roll back")
datastore      the disk storage in VMware where VMs (and snapshots)
               live
Ansible host   the Linux machine you run this tool FROM. It is not
               patched itself
Ansible        the program that does the work on the servers. You do
               not need to know it: this tool runs it for you
govc           a small program that talks to vCenter
inventory      a text file listing the servers to patch
dry run        a practice run: checks everything, changes NOTHING
sudo           how a normal user runs commands as the root
               (administrator) user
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
$ cd ansible/snap-patch-reboot-validate
$ ls

You should see:  1-requirements.sh  2-test-ssh.sh  3-test-email.sh
                 4a-setup-vcenter.sh  4b-check-servers.sh
                 4c-practice-patching.sh  4d-patch-servers.sh
                 usage.txt  input  settings  (and more)

(git clone asks for a login, or says "Permission denied"? Ask
whoever looks after the tool to give you access to the repository.)

This folder is "the tool's folder": every command in this guide
is typed there. It can be anywhere; to go back to it later:
$ cd ~/ansible/snap-patch-reboot-validate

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

It first checks it can download (this can take up to 3 minutes),
then shows what it will install and asks first: type  y  and Enter.
It uses sudo, so it may ask for YOUR password.

You should see:  All requirements present.
(Everything the tool needs is listed in docs/requirements.txt.)

govc (the program that talks to vCenter, used in step 4) is
downloaded into ~/bin/govc. No internet on this machine? On a
machine that has it, download govc_Linux_x86_64.tar.gz and
checksums.txt (latest release) from
github.com/vmware/govmomi/releases, copy both here, then:

$ ./1-requirements.sh --govc govc_Linux_x86_64.tar.gz

It checks the file against checksums.txt, makes sure govc runs on
this machine, and installs it into ~/bin/govc.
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
           it shows the line (snap_inventory_file) and the
           command that opens the file there
        3  I have a list (.ini) already: paste where it is. It
           shows the servers in it, then asks whether to save it
           in settings/settings.yml (then every step uses it, and
           you never need -i)
        3 is the default: Enter alone, or anything but 1 or 2, does 3.
    For 1: it opens the list in the vi editor. Type your servers'
    names, one per line, in the order to patch them:

        app01.example.com
        db01.example.com

    In vi: press  i  to type; when done press  Esc  then type
    :wq  and Enter (save and quit).
    A VM has another name in vCenter than the server? Add it:
        db01.example.com   vm_name=DB01-PROD
    To show what a server is for (its Purpose, in the report),
    type it after a # at the end of its line:
        db02.example.com   # Payroll database
    Never list the machine you run the tool on: it is refused.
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
set in settings/settings.yml, snap_inventory_file; "" there means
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

    snap_customer_name: "Acme Corp"           on top of every report
    snap_email_cc: ["team@example.com"]       a copy of every email
    snap_send_email: false                    no email for a while
                                             (--email ADDR still sends)

In input/request.json (for the next runs; change it when they change):

    "ticket": "CHG-12345"                    on the report, and in
                                             the email subject
    "cc": ["boss@example.com"]               a copy of the email

Leave a value as "" (or []) to leave it out. Then check again:
    ./1-requirements.sh
```

## Step 4: patching (4a and 4b once; 4c and 4d every time)

### Step 4a: Connect to vCenter: ./4a-setup-vcenter.sh (once)

```text
You need from your VMware team:
  - the vCenter address, e.g.  vcenter.example.com
  - a vCenter username and password for this tool, e.g.
    svc-patch@vsphere.local  (see "THE VCENTER ACCOUNT" below)

$ ./4a-setup-vcenter.sh

It asks for the address, the username and the password (the
password is not shown while you type). Then it:
  - fetches vCenter's certificate and shows its fingerprint.
    Answer  y  if it is your vCenter. (To be sure, open
    https://<vCenter address> in a browser, click the padlock,
    and compare the SHA-256 fingerprint.)
  - logs in once, to prove the login works
  - saves the login in ~/.config/vcenter/ (only you can read it)

You should see:  OK: VMware vCenter Server ...   and   Done.

Nothing is saved unless the login works. Run it again any time
the password changes.

Its certificate cannot be checked ("x509: certificate signed by
unknown authority")? It then asks "Skip the certificate check
(test lab only)?". Answer  n  for real servers, and ask your
VMware team for the certificate of the authority that signed
vCenter's. In a TEST LAB you may answer  y : the password then
goes to whatever answers at that address, and every run warns
about it. (To skip the check straight away:
./4a-setup-vcenter.sh --insecure. To turn it back on:
./4a-setup-vcenter.sh)
```

### The vCenter account

```text
    Ask your VMware team for an account with only these rights, on
    the VMs to patch (and read access to their hosts and datastores):
      - Read-only (System > View, System > Read)
      - Virtual machine > Snapshot management > Create snapshot
    It does NOT need to remove or revert snapshots: the tool never
    does that. Rolling back is done by a person (see UNDOING A PATCH).

    Every run checks these rights in part 2, practice runs too:
    the login must see the ESXi hosts and the VMs, and may create
    snapshots of each VM. If a right is missing, that server stops
    before anything changes, and the report says which right to add,
    and where.

STEP 4b  Check every server:  ./4b-check-servers.sh   (once; again
         after adding servers)

    $ ./4b-check-servers.sh

    Changes nothing. For every server in input/inventory.ini it checks:
      - you can log in with your SSH key
      - you may use sudo there
      - its system is supported (and it is not this machine)
      - its VM is found in vCenter
      - the vCenter login may snapshot that VM

    You should see:  Every server is ready.
    A line says [FAIL] or [WARN]? It says what to do. Fix it, then run
    step 4b again.
```

Every time you patch: step 4c (practice), then step 4d (for real).
Type them in the tool's folder. The reports go to a dated folder
in ~/snap-patch-reboot-validate-reports/ (never in the tool's folder).

### Step 4c: Practice patching: ./4c-practice-patching.sh (changes nothing)

```text
$ ./4c-practice-patching.sh

It first checks this machine (the quick checks of steps 1 to 4a)
and every server in the list (step 4b). It starts only when all
of them pass: if one does not, it shows what to fix, and nothing
is changed.

Answer the questions (see ANSWERING THE QUESTIONS). At the end you
get the report by email (and in a dated folder). Read it. Fix
anything marked FAILED before going on.
```

### Step 4d: Patch the servers: ./4d-patch-servers.sh

```text
$ ./4d-patch-servers.sh

Answer the questions (see ANSWERING THE QUESTIONS). Watch each
part. Then read the emailed report (see READING THE REPORT).
```

Only some servers this time? Give both steps the same list:

```text
$ ./4c-practice-patching.sh -l app01.example.com,db01.example.com
$ ./4d-patch-servers.sh -l app01.example.com,db01.example.com

(the names exactly as they are written in input/inventory.ini)
```

A different list of servers?

```text
$ ./4c-practice-patching.sh -i ~/lists/web-servers.ini
$ ./4d-patch-servers.sh -i ~/lists/web-servers.ini
```

## Answering the questions

At the start you are asked:

```text
Start the run?                  y
BECOME password                 your sudo password on the
                                servers (just Enter if none is
                                needed)
```

After every part (a "checkpoint"):

```text
y   yes      go on with this server
s   skip     stop this server here; go on to the next one
q   quit     stop everything
r   reboot   only offered when there were no updates: reboot
             anyway
```

At the end:

```text
    Send the email?                 y   or   n

Rules for every answer:
  - upper or lower case both work (Y, yes, YES)
  - anything else is simply asked again
  - Backspace, Delete and the arrow keys work
```

## Reading the report

Each server gets one of these results:

```text
SUCCESS   everything worked
WARNING   it worked, but look at the line marked WARNING
          (for example: a nearly full disk, a service that
          stopped)
STOPPED   you stopped it at a question, or it never started
FAILED    a part failed; the report says which one and why
```

Servers are shown by their short name (web01, not web01.example.com).

The report has one page per server, showing:

```text
Part Results       what each part (1 to 7) did, one line per
                   finding; WARNING lines in orange
Snapshot           its name, and how to roll back to it
Space check        free disk space before updating
Updates            the packages that were installed
After the reboot   kernel, uptime, failed services
Failed services    only NEW failures are a problem; services that
                   were already broken before are listed, not
                   blamed on the patching
Services           every service that changed since part 1
```

Where the files are:

```text
~/snap-patch-reboot-validate-reports/<YYYY-MM-DD>-snap-patch-reboot-validate/
    ...-<time>.pdf    the report, for printing or filing
    ...-<time>.html   the report as a web page (= the email)
    ...-<time>.txt    the report as plain text
    ...-<time>.eml    the email itself (send it again with:
                      sendmail -t -oi < FILE.eml)
    ...-<time>.log    everything that happened, in detail
```

Reports hold names, email addresses and server details. They are
never written inside the tool's own folder (that folder may be copied
to other sites).

## Undoing a patch (roll back)

If a server is broken after patching, put its VM back to the
snapshot the tool took. The report names it, e.g.
snap-patch-reboot-validate-20261215-151309-a3f9.

In the vSphere Client (web page):

```text
- find the VM
- Snapshots > Manage Snapshots
- pick the snapshot named in the report > Revert
- power the VM on
```

The tool never deletes snapshots. Delete them yourself once you are
sure the patching went well (old snapshots slow a VM down).

## Inside a run: parts 1 to 7

Each run (step 4c or 4d) goes through these parts, 1 to 7,
for one server at a time. (They are the "Part Results"
in the report, which also names the file that does each one.)

```text
Part              What it does                             Changes?
----------------  ---------------------------------------  --------
1 pre-flight      this machine: the quick checks of        no
                  procedure steps 1 to 4a (1-requirements.sh
                  --preflight); if something is missing
                  it shows what it would install and
                  asks first.
                  Each server: logs in (SSH), checks
                  sudo and the system type, and records
                  every service
2 vCenter         checks the vCenter login (sees hosts,    no
                  VMs, snapshots; may snapshot this VM),
                  finds the VM, checks it IS this server,
                  lists its snapshots, checks disk room
3 space/preview   lists the updates (installs nothing),    no
                  checks free disk space on the server
4 snapshot        takes the snapshot and checks it         YES
5 update          checks the snapshot is still there,      YES
                  then installs the updates
6 reboot          restarts the server and waits for it     YES
                  (no updates = no reboot, unless you
                  answer "r" or set it to always reboot)
7 validate        checks kernel, services and disks, and   no
                  compares every service with part 1
```

Practice patching (4c) does parts 1, 2, 3 and 7 (and checks there is
room for the snapshot). No snapshot, no update, no reboot.

## When something goes wrong

```text
"[MISS] vCenter login"  or  "missing credentials file"
    Run:  ./4a-setup-vcenter.sh (step 4a)

"Login failed: incorrect user name or password"
    Check them with your VMware team, then run ./4a-setup-vcenter.sh
    again.

"Missing sudo password"  or  "Incorrect sudo password"
    Type your sudo password at the start (BECOME password).

"Permission denied (publickey)"  or  "UNREACHABLE"
    The SSH key is not on that server. Run:  ./2-test-ssh.sh (step 2)

"no VM named ... in vCenter"
    The VM has another name in vCenter (even just other upper/lower
    case). That server stops before any change, and the message shows
    the whole line to put in input/inventory.ini instead. Step 4b
    (./4b-check-servers.sh) shows the same line before a run.

"Not enough free space for the snapshot"
    The datastore is too full. Ask your VMware team.

"Not enough free space for the update"
    The server's disk is too full: free some space on it.

"VM ... has independent disks"
    Snapshots cannot cover those disks: patch that server another
    way.

"sendmail not found"
    This machine has no email: the report is still written. For
    email, ask your Linux or mail team to make sendmail work here,
    then test it:  ./3-test-email.sh (step 3).

"another snap-patch-reboot-validate run is already in progress"
    Only one run at a time: wait for the other run to finish (it ends
    by itself), then type the same command again.
```

Still stuck? The .log file next to the report has every detail.

## Options, settings and files

2-test-ssh.sh and 3-test-email.sh [options]

```text
-i FILE        the list of servers (default: snap_inventory_file,
               else input/inventory.ini)
-h             help
```

4c-practice-patching.sh and 4d-patch-servers.sh options (all
optional; give both the same ones):

```text
--dry-run, -n        practice run (that is what 4c-practice-patching.sh does)
-i FILE              the list of servers (default:
                     snap_inventory_file, else input/inventory.ini)
-l NAME,NAME         only these servers
--email ADDRESS      email the report there (default: the address
                     the email test saved, input/email.txt)
-r FILE              the request file: ticket, cc
                     (default: input/request.json)
-o FOLDER            where reports go (default: where you are;
                     from the tool's folder:
                     ~/snap-patch-reboot-validate-reports)
--no-email           write the report, but do not email it
-y, --yes            ask no questions (for automatic runs);
                     needs sudo without a password
-K                   with --yes: still ask for the sudo password
-h, --help           short help

Anything after  --  goes to Ansible, e.g.  -- -v  (more detail)
```

input/request.json (optional; see OPTIONAL in PREPARE):

```text
{
  "ticket": "CHG-12345",
  "cc":     ["ops-team@example.com"]
}
```

Settings: settings/settings.yml has every setting, each explained
there. The ones changed most often:

```text
snap_reboot_even_without_updates   false   reboot even when
                                            there were no updates
snap_packages_to_skip              []      packages to leave
                                            alone
snap_services_that_must_run        []      services that must be
                                            running afterwards
snap_snapshot_min_free_gb          20      datastore room needed
                                            for the snapshot (GB)
snap_disk_nearly_full_percent      90      disk use -> WARNING
snap_vcenter_datacenter            ""      only needed when
                                            vCenter has more than
                                            one datacenter
snap_customer_name                 ""      customer name on the
                                            reports ("Prepared for")
snap_email_cc                      []      always copy these
                                            addresses
snap_send_email                    true    false = no email
                                            (--email still sends)
```

More options for a server, in input/inventory.ini (add them on the
server's line, after its name, with a space between):

```text
vm_name=DB01-PROD
    its VM has another name in vCenter (normally the server's
    short name, e.g. app01 for app01.example.com)
ansible_user=jdoe
    your user name on that server, if it is not the same as on
    this machine
ip=192.0.2.12
    the server's IP address: use it when this machine cannot
    find the server by its name (test:  ping -c 1 <name> ).
    Ansible calls it ansible_host; that works too.
snap_services_that_must_run='["httpd","postgresql"]'
    services that must be running after the reboot
Any setting from settings/settings.yml works the same way.

Example line:
    db01.example.com   ip=192.0.2.12   vm_name=DB01-PROD
```

To change a setting for one run only:

```text
$ ./4d-patch-servers.sh \
      -- -e snap_reboot_even_without_updates=true
```

The tool's folder. On top: only what you type or edit.

```text
1-requirements.sh          step 1: check / install what this machine needs
                           (--govc FILE: install govc offline)
2-test-ssh.sh              step 2: test SSH to your servers
3-test-email.sh            step 3: test email
4a-setup-vcenter.sh        step 4a: connect to vCenter
4b-check-servers.sh        step 4b: check every server
4c-practice-patching.sh    step 4c: practice patching
4d-patch-servers.sh        step 4d: patch the servers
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
                       checks/4b3-vm.sh (each can run alone)
docs/                  USAGE.md (this guide, formatted) and
                       requirements.txt (what is needed)
lib/                   helper programs (vCenter, PDF, email)
ansible/               the playbook and its steps (tasks/:
                       the files named in the report's Step
                       Results), templates/ (the reports),
                       group_vars/all.yml (a link to
                       settings/settings.yml)
tools/                 for whoever maintains the tool:
                       usage-to-md.py (makes docs/USAGE.md
                       from usage.txt)
```
