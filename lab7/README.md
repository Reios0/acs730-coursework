# Lab 7

## 1. Pinned tool versions

The lab uses kubectl v1.31.1, kind v0.24.0 and kubeconform v0.8.0, all installed by `scripts/install-lab-tools.sh lab7`. The tools are all pinned to avoid version mismatches, which can cause issues like skewed warning messages and non-existent API calls. The CI workflow installs the same kubeconform v0.8.0, so the check on GitHub and the check on my workstation are aligned in what `-strict` means.

## 2. Why kind on an EC2 workstation and not EKS

kind on an EC2 workstation and not EKS because of cost. We are only given $50 for the whole term and EKS bills by the hour regardless if anything is deployed. On the other hand, kind runs as Docker containers on a machine I'm already running and paying for to do my work on. Using EKS is definitely possible because `eks:CreateCluster` is permitted for Learner Lab, but kind is more cost-effective for our purposes.

## 3. What a label selector does

A Deployment's `selector.matchLabels` is how it recognises its own pods. The Service's `selector` is a separate match that decides which pod IPs go into its Endpoints. The selectors are not inherited between each other so both needs to be correct. A disagreement between the Deployment's selector and the pod template labels can cause pod creation to go on forever and never be counted as its own. If the Service selector matches nothing, then `kubectl get endpoints` will show `<none>` and curl won't do anything even if the pods are Running.

## Rebuilding from nothing

`lab7/scripts/create-cluster.sh` does it in one command. It deletes any existing `acs730` cluster, creates a new one from `lab7/kind-cluster.yaml`, builds `acs730-lab4:v1` from `lab4/` and loads it into the node, then applies the manifests and waits for the rollout. `namespace.yaml` should be applied on its own first. Otherwise, a failure with the `namespaces "lab7" not found` error may occur due to `kubectl apply -f lab7/k8s/` reading the folder in filename order, so `configmap.yaml` and `deployment.yaml` may execute before the Namespace even exists.

## Why v1, and why kind load

The image is tagged `v1` because `latest` only means whatever was pushed last, so there would be no answer to which code is running and nothing for a rollback to return to. `kind load docker-image` is needed because the kind node is its own container with its own image store, and there is no registry for it to pull from. Before I ran it, both pods sat in `ErrImagePull` and then `ImagePullBackOff`. Once the image was loaded they recovered without a re-apply, since the kubelet keeps retrying the pull.

## Why NodePort

kind has no cloud provider, so `type: LoadBalancer` would be created without complaint and leave `EXTERNAL-IP` as `<pending>` forever, with no error anywhere. NodePort opens a fixed port on the node. 30080 is the one `kind-cluster.yaml` maps through to the workstation's loopback.

## What scaling showed

`week09-scaling.txt` shows the Deployment at 2/2 before and 4/4 after `kubectl scale --replicas=4`, with four pods listed. The two original pods kept their age, so scaling added pods and restarted nothing. Deleting every pod did not leave me with zero because the ReplicaSet replaced them within seconds since the declared count was still 4. I set it back to 2 afterwards.

## Why a GitHub-hosted runner cannot reach the cluster

The runner cannot reach the cluster because of reachability and not permissions. The kind server listens on 127.0.0.1 in a Docker container on the workstation without any public address or DNS name. There is also a security group that denies unauthorized inbound traffic to the workstation. As such, there is nothing to connect to for a GitHub runner. On the other hand, a self-hosted runner works because it exists on the workstation and polls GitHub outbound for jobs, then runs it alongside the Docker and cluster. `lab7-ci.yml` is fine because it only reads manifest files and never touches a cluster.

## Self-hosted runner risk

A self-hosted runner runs the workflow from the triggering commit on my machine as my user, instance profile, and kubeconfig. If a workflow triggered on a forked pull request, an outsider's code would run on my workstation. 

To circumvent that risk:
- `lab-deploy.yml` only triggers on push to `main` without a `pull_request` trigger.
- Fork pull request workflows require approval for all external contributors.
- The deploy uses the `lab7-deployer` ServiceAccount instead of cluster-admin.
- The runner is stopped, uninstalled, and removed from GitHub at the end of the lab, and `gh api` will report 0 runners.

There are still some residual risks. Anyone who can push to `main`, regardless if it was me or someone holding my credentials, can still execute arbitrary code on the workstation as `ec2-user` with the LabRole profile and docker group membership (pretty much root access). The mitigations reduce who can trigger the job but does nothing about what a trigger can do. The control that would shrink it is an ephemeral runner, or any runner on a throwaway machine that is not also on my workstation.

## What the ServiceAccount can/cannot do

`week10-auth-can-i.txt` shows yes for patching deployments in `lab7` and no for deleting deployments, reading secrets, creating namespaces, and deleting nodes. A deploy can change ConfigMaps, so those are writable. Secrets are not readable because that would expose credentials. The pods still get `APP_TOKEN` because the kubelet resolves a `secretKeyRef` under its own identity instead of the deployer's.

## Why rollout status is its own step

`kubectl set image` succeeds once the API server accepts the edit, regardless of whether or not any pod starts. `rollout status` exiits non-zero if the rollout doesn't finish, and as its own step that fails the job. Without it, the broken deploy would've shown green.

## Rollback

I broke the readiness probe path and merged it. The new pods stayed at 0/1 while the old ones kept service, and after a few seconds the job went red on the rollout step. `kubectl rollout undo`, restored the previous template. It ran as the deployer with the `replicasets` rule in the Role. Undo only changed the cluster, so `main` still held the broken path. I committed the fix so the next deploy wouldn't reapply it.

## Experiments

### Experiment 2 (Week 10): Defeat the rollout gate

Prediction: with `|| true` on the rollout step and the readiness probe broken again, the run would be green. `kubectl -n lab7 get pods` would show the new pods stuck at 0/1 while the two old pods stay Running at 1/1, so the app will keep serving the old version.

`|| true` replaces the exit code of `rollout status` with 0, so the step passes even when the rollout times out. The job  reports success for a deploy that never finished. `continue-on-error: true` on the step, or moving it into the `if: always()` reporting step, creates the same issue because in each case its exit code can no longer fail the job. The gate only works as a plain `run:` step after `set image`.

### Experiment 4 (Week 10): Test the trigger, not the permissions

Prediction: opening a pull request would run only `lab7-ci`, on a GitHub-hosted `ubuntu-latest` runner. `lab7-deploy` would not run at all, since it triggers on push to `main` only.

`lab7-ci` is safe on `pull_request` because it runs on a throwaway GitHub VM with no route to my workstation, my cluster or my instance profile. `lab7-deploy` runs on the self-hosted runner, so if it triggered on pull requests, a fork author could run their own code on my machine. "Require approval for all external contributors" is a second layer, not the control itself. It depends on a person approving the right thing, while removing the `pull_request` trigger means that path doesn't exist.
