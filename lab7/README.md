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

## Experiments

