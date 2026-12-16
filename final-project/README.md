# Final Project

## Introduction and the split
The frontend runs in a container because it is stateless, changes on every merge, and rebuilds fast, so a rolling update suits the needs. It was also already containerised in week 4. The backend runs on a VM because it is long-lived and it needs a configured OS with a stable host identity, which the Ansible role provides (and pod would not). 

The frontend will call the backend so there is no need for inbound rule on the workstation (where the containers live). The backend's security group just needs to allow one source address (the workstation).

## Architecture overview

## Terraform and module reuse

## Configuration layer

## Pipeline and credentials

## Monitoring

## Security scan

## Design decision

## Cold start

## What I would do differently

## Course retrospective
