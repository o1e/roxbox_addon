.PHONY: lint check lint-ansible syntax inventory tasks

ANSIBLE_NAVIGATOR ?= ansible-navigator
ANSIBLE_EXEC = $(ANSIBLE_NAVIGATOR) exec --
SNOBOX_ROOT ?= ../../..
SNOBOX_INVENTORY ?= $(SNOBOX_ROOT)/inventory/inventory.yml
ROXBOX_INVENTORY ?= inventory
SITE_PLAYBOOK ?= playbooks/site.yml

lint: check lint-ansible syntax inventory tasks

check:
	@if git rev-parse --is-inside-work-tree >/dev/null 2>&1; then git diff --check; fi

lint-ansible:
	$(ANSIBLE_EXEC) ansible-lint

syntax:
	$(ANSIBLE_EXEC) ansible-playbook -i $(SNOBOX_INVENTORY) -i $(ROXBOX_INVENTORY) --syntax-check $(SITE_PLAYBOOK)

inventory:
	$(ANSIBLE_EXEC) ansible-inventory -i $(SNOBOX_INVENTORY) -i $(ROXBOX_INVENTORY) --graph >/dev/null
	$(ANSIBLE_EXEC) ansible-inventory -i $(SNOBOX_INVENTORY) -i $(ROXBOX_INVENTORY) --list >/dev/null

tasks:
	$(ANSIBLE_EXEC) ansible-playbook -i $(SNOBOX_INVENTORY) -i $(ROXBOX_INVENTORY) $(SITE_PLAYBOOK) --list-tasks >/dev/null
	$(ANSIBLE_EXEC) ansible-playbook -i $(SNOBOX_INVENTORY) -i $(ROXBOX_INVENTORY) $(SITE_PLAYBOOK) --list-tags >/dev/null
