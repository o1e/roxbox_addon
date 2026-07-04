# SNObox Add-on Agent Instructions

This repository is a SNObox add-on for upstream StackRox. It follows the SNObox
Ansible repository model and the add-on authoring contract documented in the
SNObox core repository under `docs/addons/`.

## Scope

- This add-on consumes an existing SNObox Single Node OpenShift cluster.
- The managed-object inventory group is `snobox`.
- The add-on owns only StackRox resources.
- The upstream StackRox operator is installed with the community Helm chart,
  not through OpenShift OperatorHub or RHACS OLM subscriptions.
- Product-specific logic must stay in this repository, not in SNObox core.
- Runtime state, downloaded collections, caches and generated artifacts must
  stay out of git.

## Configuration

- Inventory is the public configuration API.
- Add-on defaults live in `inventory/group_vars/snobox/`.
- Host-specific overrides live in `inventory/host_vars/<host>/`.
- Keep StackRox resource `apiVersion`, `kind`, `metadata` and `spec` in inventory
  defaults so version and resource-shape changes do not require task edits.
- Keep secrets out of git. Fake lab defaults must remain clearly overrideable.

## Playbooks

- `playbooks/site.yml` is the default entry point.
- Playbooks only orchestrate roles and map inventory variables explicitly.
- The playbook maps SNObox `sno_*` variables into role-local `roxbox_*`
  variables.
- Do not add Kubernetes resource-management tasks directly to playbooks.

## Roles

- Roles consume role-local variables only.
- Do not read SNObox global variables directly inside role tasks.
- `tasks/main.yml` is a dispatcher.
- Task files are split by StackRox phase or feature and use the `roxbox_` prefix.
- Use fully qualified collection names.
- Keep waits and validations close to the resources they validate.

## Testing

Use the repository checks before committing:

```bash
make lint SNOBOX_ROOT=/workspace/snobox
```

Do not run live-cluster install, uninstall or destructive validation unless the
operator explicitly asks for it.
