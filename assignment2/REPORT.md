# Assignment 2

## Introduction

This assignment configures the same web server in two ways and compares them. The first way has Terraform launch the instances and an Ansible role configure them after boot, which then runs from a GitHub Actions workflow straight after `terraform apply`. The second way has Packer bake the same role into a golden AMI, so an instance launched from it needs no configuration step. The Ansible side finds its hosts through a dynamic inventory keyed on a tag and reaches them over SSM, so there is no SSH key and no inbound port 22. I timed both paths from launch to the first successful HTTP response and used those numbers to decide which approach suits which kind of team.

## Dynamic inventory

Terraform writes two tags on every instance, `Assignment = assignment2` and `Role = web`. The inventory file `inventory/assignment2.aws_ec2.yml` uses the `amazon.aws.aws_ec2` plugin and filters on those tags and on the running state. There are no instance id or IP address in the repository, so the tags are what links Terraform and Ansible. I replaced instances several times while working and never edited the inventory.

The plugin names each host by instance id because the SSM connection plugin connects by id. A `keyed_groups` block builds the `role_web` group from the `Role` tag, and `group_vars/role_web.yml` attaches the connection settings to that group.

There were three details that I had to be careful with. The file name must end in `aws_ec2.yml` or the plugin skips it without a message. The plugin has to be listed under `enable_plugins` in `ansible.cfg`. Lastly, The region in the inventory has to match the instances. If any of these is wrong, `ansible-inventory --graph` prints only `@all` and `@ungrouped` with no error. 

A static list will fail after the first replace or scaling because it will point at machines that no longer exist.

## Role structure

The role was created with `ansible-galaxy role init webserver` and keeps the generated layout. There are six tasks in `tasks/main.yml`: install packages, create an unprivileged service account, create the application directory, render the landing page, render the systemd unit, and enable and start the service. None of the tasks uses `shell` or `command`.

`defaults/main.yml` holds `app_user`, `app_dir`, `app_port`, `site_title` and `build_tag`. I put them in defaults because that is the lowest precedence, so a caller can override them which is what Packer did (it passed`build_tag=golden-ami` with `--extra-vars`).

There are two Jinja2 templates: `index.html.j2` and `acs730-web.service.j2`. `index.html.j2` produces the page (title, host name, private IP, build tag) and `acs730-web.service.j2` produces the unit file (user, directory, port). A handler restarts the service only when the unit file changes. A restart written as a normal task would report a change on every run.

## Idempotency proof

I replaced both instances before the first run so that run 1 can have some changes. Run 1 ended with `ok=8 changed=6 failed=0` so the handler restarted the service. Run 2 (with no edits) ended with `changed=0` and `failed=0`. A clean second run shows that every task checked the state of the host and found it already matched, and not that it did nothing. The modules involved all compare before they write. I avoided `state: latest`, restart tasks and anything time-based in the templates, since each of those makes a task report a change on every run.

## Pipeline integration

I chose Ansible over SSM. The workflow `.github/workflows/assignment2-deploy.yml` installs Ansible, boto3, the two collections and the Session Manager plugin, configures the session credentials, then runs `terraform init`, `plan` and `apply`. The converge is the step directly after apply. A short retry loop waits for the SSM agent to register before the playbook starts, because `terraform apply` returns when EC2 reports the instances as running, which is around a minute or so before the agent connects. A push only does the plan, with apply and converge running only on a manual dispatch with `apply` set to true.

SSM suits this setup because nothing has to be opened or stored. There is no need for inbound ports or private keys, and the connection uses the same session credentials that the rest of the workflow already uses. However, file transfer needs an S3 bucket (I used one from a previous lab), and the Session Manager plugin has to be installed on the runner each run. The workflow also has to wait for agent registration.

I did not choose the ephemeral key pair. It needs port 22 reachable from the runner, and GitHub-hosted runners come from a large, changing set of addresses. That means either a security group rule that needs to be rewritten on each run or a rule open to the world which is a security risk.The generated key also has to be deleted by a step that runs even when earlier steps fail, which is one more thing that can go wrong.

The remaining weakness is the credentials themselves. They are session credentials stored as repository secrets, and their only protection is that they expire when the lab session ends. OIDC would be the better answer, but Academy does not allow creating the provider or the role. 

## Golden AMI

A golden AMI is an image with the web server already installed and running, so an instance launched from it doesn't need configurations after boot. I built mine with Packer, using the template `packer/web.pkr.hcl`. 

When I run `packer build`, it will do the following:
1. Launch a temporary instance from the latest Amazon Linux image.
2. Connects over SSH and runs `ansible/site.yml`, which is what the pipeline uses. Build tag is modified so it clearly states which path produced it.
3. Stops the instance and saves the disk as an AMI with tagging.
4. Deletes the temporary instance, security group, and key pair.

Because the build runs the same thing as the pipeline, there is only one definition of the server. I ran the build from my workstation instead of the pipeline, which finished in around 3 minutes. Packer opened port 22 on its temporary security group in step 2's connection so for the 3 minutes while it was building, the group allowed port 22 from anywhere. Once Packer is done, it deleted the group and the key pair, so no keys are stored. It would've been better to limit the group to my own address in hindsight.

## Boot-time comparison

I measured both paths from the same two clock positions. The clock starts at the `LaunchTime` EC2 reports for the instance and stops at the first HTTP 200 from its public address. Both evidence files state those positions above the number.

| Path | Runs | Launch to first 200 |
| --- | --- | --- |
| Terraform, then Ansible over SSM | 1 | 137 s |
| Golden AMI | 1 | 74 s |

The numbers are in `evidence/boot-to-ready-ansible.txt` and `evidence/boot-to-ready-golden.txt`. On the converge path the time goes to the SSM agent registering, the package install, the template renders and the service start. The time cost is repeated on every launch for the converge path. On the other hand, the golden path booted with everything already in place. The work didn't just magically disappear, but moved to the build instead. The time cost for the golden path is slightly over 3 minutes, and is paid for every time the image needs to change. 

## Comparison

Baking moves work from launch time to build time. A bake costs 191 seconds once per change, and every instance launched from the image afterwards is ready 63 seconds sooner (74 seconds vs. 137 seconds). Baking comes out ahead when a change is followed by four or more launches, since 191 divided by 63 is around 3.

For a team that deploys dozens of times a day, I would recommend the Ansible coverge for changes and rebake the base image on a schedule. Baking every deploy would add about three minutes of waiting to each one. A converge updates running servers in the time the playbook takes, and it is safe to run again because the second run changes nothing. Packages and other slower parts can sit in the image so that new instances start quickly.

For a team that deploys once a month, I would bake. Three minutes once per month costs almost nothing, and the result is a single image that can be audited and rolled back. Instances start the same way every time and do not depend on a package mirror being up.

Patches and upstream changes work differently in each model, with their own pros and cons. A converge gets a patch onto running servers faster, but servers that someone edits by hand can cause drift. With images, a patch needs a new image and replacement instances, which is slower but keeps every server identical. If an upstream package changes, a converge picks up the new version on each launch, which means that a bad release can break the new instances. An image keeps the version it was built with.

## Conclusion

The approach I would adopt is a mix: bake the base image with the slow-moving parts and run the role at launch for the part that changes often. Because both paths use the same role, that costs nothing extra. The measured time gap will be the decider on how much goes into the image.

The two builds ended in the same place. The Packer log and the first idempotency run both show `ok=8 changed=6` against a fresh host, so the image holds what the converge produces and the only difference between the paths is when that work happens. Measuring it showed that difference is small at this scale: 63 seconds per launch vs. a 3 minute build. The decision ultimately depends on how often instances are launched and how often the configuration changes, and not just on the speed alone.
