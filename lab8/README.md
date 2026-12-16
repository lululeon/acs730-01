# Lab 8

## Why more than 2 PRs

Lost track of the note saying only 2 PRs; it kept asking for evidence and on the workstation I can't take screenshots and add them to markdown docs easily, so i tend to pull the branch locally to get that to work (in vscode). **The 2 commits of interest are**:
- [SHA# d440d8f](https://github.com/lululeon/acs730-01/pull/59/commits/d440d8f91fe082a28fb68aa050359c9cca4501bd)
- [SHA# 1dee3af](https://github.com/lululeon/acs730-01/pull/59/commits/1dee3af6d648811a99c9773acaf310f7a0b1a03d)

## Questions

### The required check

The required check relied on a classic git branch protection rule, targeting the `main` branch and looking for the check named `tfsec` specifically - i.e. the [workflow](../.github/workflows/lab8-policy.yml) job named `tfsec`.
These settings are under **<repo> > settings > branches > classic branch protection. They ensure that unless the `tfsec` check passes, the pr cannot be merged. Confirmation of the branch protection rule is found [here](./evidence/required-status-checks.json).

### The misconfiguration, the block and the fix

The first misconfiguration intentionally introduced `0.0.0.0/0` as the ingress cidr for ssh. This would allow ssh from anywhere, including a malicious actor's machine. In contrast, a `/32` cidr restricts traffic to a single IP address: this is more secure because at the very least an attacker would first have to find a way to spoof the IP address specified. Tfsec marked this CRITICAL, as a network settings like this are a major security vulnerability. The 2nd misconfiguration removed disk encryption from the volume and then removed mention of the encryption key so that it would pass muster with terraform apply. However, tfsec is able to catch this vulnerability too, and rated it HIGH. Because these were caught by tfsec, it returned a non-zero exit code, which is a failure. The branch protection rule detected that this specific job had failed, on a PR with `main` as the base branch... so it blocked merging. This is captured [here](./evidence/tfsec-before.txt). Once these changes were rolled back, merging was [enabled again](./evidence/tfsec-after.txt). Here is the [merge status before](./evidence/pr-mergeable-blocked.json) and the [merge status after](./evidence/pr-mergeable-passing.json)

Screenshot of successful block via branch protection rule:
![branch protection triggered](./evidence/pr-blocked.png)

Screenshot of passing workflow:
![pr checks pass](./evidence/pr-passing.png)

### The policy, the ignore and the scan.

For me, the policy was created just fine. I had to delete it and add a note. See proof that the automation vocareum lab was used [here](./evidence/iam-create-policy-accessdenied.txt)

The ignore: this provided an example of how a broken rule flagged by tfsec can be silenced: it's useful to add a comment and mention the decisionmaker (to have an audit trail / accountability). The actual rule must be specified precisely, like _tfsec:ignore:<rulename>_  (eg. `tfsec:ignore:aws-s3-enable-versioning`). Additionally, it has to be placed directly above the offending resource definition otherwise it will not take effect and tfsec will still warn.

The gitleaks scan: Of note is the fact that it was ran without `--no-git`, so it walked every branch in history in order to do a thorough scan. This is useful for catching problematic commits that revealed secrets or credentials, which were removed in a subsequent commit, becuase they are still retrievable via git history. In my case no issues were found. That said, there was a post-midterms it history re-write due to tf state file check-in. Perhaps gitleaks may have found something otherwise.


## IAM role choices

- **aws:RequestedRegion**: this is in the `LabComputeInUsEast1Only` allow permission. It makes sure that all the ec2 actions listed can only take place in us-east-1 otherwise the action will be blocked. All the labs target this region and therefore that is the monitored region; bad actions taking place elsewhere would be more likely to be missed, so this prevents that from happening in the first place.
- `"arn:aws:s3:::acs730-lab8-*"`: Restricting s3 actions to this arn prefix ensures s3 actions are scoped to this lab (lab8) only. The prefix with the `/*` suffix relates to bucket entriesspecifically. This rule basically stops lab8 policy bleeding over to the other `lab*` resources.
- **iam:PassRole**: this allows ec2 to assume the LabRole instance role that we attach to workstation, and only this service can assume it.
— `iam:*` denies: this is to ensure that no privilege escalation can take place by taking specific, potentially dangerous actions on IAM resources directly. In particular it includes a prohibition on `CreatePolicy`, which is why an attempt to do via terraform will be blocked. ***UPDATE***: was able to create policy!! Correct vocareum lab. _Deleted_; added deletion proof to the evidence file.
