# Final Project

## Introduction and the split
This project deploys a small two-service application using the tools we learned throughout the semester. A Flask frontend runs as a container in a kind cluster on my workstation. A small API runs on an EC2 instance that Terraform builds using modules from Assignment 1 and Ansible roles from Assignment 2. There is only one pipeline that runs on a self-hosted runner which deploys everything when a merge happens on `main`.

I put the frontend in a container because it is stateless, changes with almost every merge, and rebuild in seconds (or very quickly) so a rolling update suits it. It was also already containerised from a previous lab. The backend is long-lived that needs a configured OS and a stable host identity, which Ansible gives through a role and a pod would not.

The frontend calls the backend, so there is a dependency from the pod to the VM. That dependency direction means that the workstation (where the pods live) doesn't need any inbound rule. The backend's security group allows port 80 from one address (the workstation's public IP). The Pod traffic will leave through Docker's NAT so the backend can see the workstation's address. The workstation's address changes whenever it is stopped and started so the pipeline will have to work it out again on every run with Terraform updating the security group to match it.

## Architecture overview
Diagram (hopefully Mermaid works):
```mermaid
flowchart LR
  M[Merge to main] --> R[Self-hosted runner on the workstation]
  R -->|terraform apply| V[Backend VM, EC2]
  R -->|ansible over SSM| V
  R -->|build, kind load, kubectl| F[Frontend pods in kind]
  F -->|GET /info.json| V
  V --> C[CloudWatch status alarm]
```

A request to the frontend's `/status` will make the pod fetch `/info.json` from the VM. The backend is the Ansible role's web server and `info.json` is simply a template that contains the VM's host name. This means that the response will change depending on the machine that responds. You can see this happening in `app-response.txt`.

On the deployment side, a merge will trigger the workflow. The runner will apply Terraform, converge the VM with Ansible through SSM, build the image, load it into kind, apply the manifests, then waits for the rollout and then calls `/status` as a smoke test.

## Terraform and module reuse
The environment calls the module with this line in `final-project/terraform/dev/main.tf`:
```source = "../modules"```

The module is a copy of the one from Assignment 1. However, these are the changes that I've made to conform to tfsec:
- `http_cidrs` is a new input with no default value, created so a scan of the module does not see an open range. The environment will pass the workstation's address through it.
- The subnet no longer give out public IPs. The instances will ask for it with `associate_public_ip_address`.
- The instances requires IMDSv2 and root encryption.
- `install_nginx` is a switch that defaults to `true` that  will be switched to `false` for the final project. This is just to avoid any risks of breaking anything from changing modules from Assignment 1 too much.

I couldn't think of a way to deal with the egress finding since dnf and SSM don't have fixed endpoints (at least I don't think so), and I don't have VPC endpoints. That is the only tfsec finding that I suppressed for the entire project. 

I kept the directory layout from Assignment 1, with only `dev` being applied as the environment. `staging` and `prod` isn't a part of this project.  

## Configuration layer
The VM is configured by the `webserver` role from Assignment 2, which is copied into `final-project/ansible/`. I did change it to have a task that renders `info.json` from a template, which is the entire backend API. The investory is the same `aws_ec2` plugin from before, but filters based on `Project=final-project` tag and building a `role_api` group from the `Role` tag. Both tags come from the provider's `default_tags` (`final-project/terraform/dev/main.tf`), so the module doesn't need to change anything for the inventory to find the instance. The connection is through SSM, with the state bucket in charge of file transfers so there isn't any need for a key pair or port 22.

The first run in the project did all the work with the second run not changing anything. The recap can be found in `config-layer.txt` but to summarize: the first run had ok=9 and changed=7 while the second run only had ok=8. Every task in the second run checked the host and found that it already matched so there wasn't need for any additional work.

## Pipeline and credentials
There aren't any long-lived AWS credentials anywhere in this project. Terraform, Ansible, and kubectl all run on the self-hosted runner using the workstation's instance profile with nothing stored in GitHub. If this was a real AWS account and not a learning environment, then it would've been better to use an OIDC trust policy.

The deploy workflow only starts on a push to `main`, with a path filter for `final-project/**`. It excludes the evidence folder and this report so commits for those will not rebuild anything. The workflow will never run on `pull_request`. Pull requests use a separate workflow on GitHub-hosted runners with no access to my workstation and no AWS identity. That workflow checks for `terraform fmt` and `validate`, along with running kubeconform and tfsec.

Running the pipeline twice is safe because Terraform finds nothing to change on the second run, Ansible reports `changed=0` and the deployment is applied without any change. A concurrency group stops two runs from overlapping and has `cancel-in-progress` off so an apply won't be stopped halfway.

If, for whatever reason, a bad image merges then the new pods would never become Ready and `kubectl rollout status` will fail the job. The old pods will still keep serving because a rolling update will only bring up new pods before removing old ones. 

## Monitoring
The alarm `final-project-dev-backend-status` will watch `StatusCheckFailed`. It uses a 60-second period over two periods with a threshold of zero so it goes to ALARM if EC2 reports a failed system/instance check for two minutes. I chose this metric over CPU because it's easier to know whether the VM is working or not, and it reaches OK much faster.

The monitoring only covers the VM. The container side is covered through the readiness probe and by the pipeline's smoke test, which fails unless the backend answers through the frontend.

## Security scan
tfsec will run on every pull request that applies to `final-project/` at HIGH and above. The job is called `tfsec` and it is a required check on `main`. I removed previous checks from Lab 5 from the required list because they aren't used anymore and it blocks every time. 

To prove that it will properly block, I opened a pull request that opened the backend to `0.0.0.0/0`. tfsecond failed it and GitHub reported the merge state as `BLOCKED` with the attempt refused. Although it was not a required evidence, I still included it as `scan-blocked.txt`. If you looked at my commit history and found that the pull request went through, that was because I haven't added tfsec to the required check at that point in time (fixed it afterwards).

## Design decision
A decision I've made is how the pipeline gets AWS access. We were using `refresh-gha-creds.sh` to push the lab's session credentials into GitHub secrets for most of the semester but I ran Terraform and Ansible on the self-hosted runner (with its instance profile) for this project instead.

An advantage of this approach is that there won't be any AWS secret in GitHub at all, nothing that expires in the middle of a run, and one less script to deal with. It is easier to show as the first step of the job prints the assumed-role identity and the count of AWS key variables, which are zero.

A disadvantage of this approach is that a hosted runner can't do the deploy and the runner becomes something to protect. It runs merged code with the workstation's role but it was made acceptable by using a main-only trigger, path filter, required scan, and keeping pull requests on hosted runners. If I had used GitHub secrets, a stolen secret would expire with the session. With the instance profile, a compromised runner can hold a role for as long as the instance is up.

In exchange for more control and not needing to push or manage separate deployment credentials, I've traded off the isolation benefits and the protection against persistent access.

In an actual AWS account, neither approach will be used. Each environment would get its own role with the pipeline getting it through the OIDC trust policy pinned to a specific environment.

## What I would do differently
I would check the branch protection rules earlier so I don't spend as much time on figuring out why the PR merge can still happen even though the tfsec status check failed. I would also name my deploy file properly so it doesn't look so ugly (`final=project-deploy.yml`).

## Course retrospective
I haven't had a deeper look in concepts past Kubernetes so that's something I want to review during the break. I'd also like to practice all the tools that we've used throughout the term. Thanks to all the detailed instructions from the labs, I feel confident in using the tools with something open on the side (documentations or instructions) but not by myself. I want to become proficient in these tools because they are something I see myself using a lot in the future.
