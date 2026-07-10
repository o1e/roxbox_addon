#!/usr/bin/env bash
set -euo pipefail

STACKROX_NS="${STACKROX_NS:-stackrox}"
OPERATOR_NS="${OPERATOR_NS:-stackrox-operator-system}"
OPERATOR_RELEASE="${OPERATOR_RELEASE:-stackrox-operator}"
DELETE_COMPLIANCE_OPERATOR="${DELETE_COMPLIANCE_OPERATOR:-true}"
COMPLIANCE_NS="${COMPLIANCE_NS:-openshift-compliance}"
SNOBOX_ROOT="${SNOBOX_ROOT:-$(pwd)}"

discover_kubeconfig() {
  local -a kubeconfigs

  if [[ -n "${KUBECONFIG:-}" ]]; then
    printf '%s\n' "$KUBECONFIG"
    return 0
  fi

  if [[ ! -d "$SNOBOX_ROOT/state" ]]; then
    return 1
  fi

  mapfile -t kubeconfigs < <(
    find "$SNOBOX_ROOT/state" \
      -path '*/ocp/auth/kubeconfig' \
      -type f \
      | sort
  )

  case "${#kubeconfigs[@]}" in
    0)
      return 1
      ;;
    1)
      printf '%s\n' "${kubeconfigs[0]}"
      ;;
    *)
      {
        echo "Found multiple kubeconfigs under $SNOBOX_ROOT/state."
        echo "Set KUBECONFIG explicitly and rerun:"
        printf '  %s\n' "${kubeconfigs[@]}"
      } >&2
      return 2
      ;;
  esac
}

KUBECONFIG="$(discover_kubeconfig)" || {
  cat >&2 <<EOF
Could not determine kubeconfig.

Run from the SNObox repository root, set SNOBOX_ROOT, or set KUBECONFIG:

  KUBECONFIG=./state/<cluster>/ocp/auth/kubeconfig $0
EOF
  exit 1
}

oc_cmd() {
  oc --kubeconfig "$KUBECONFIG" "$@"
}

remove_stackrox_finalizers() {
  local namespace="$1"
  local kind
  local name

  for kind in central securedcluster; do
    while IFS= read -r name; do
      [[ -z "$name" ]] && continue
      oc_cmd patch "$name" -n "$namespace" --type=merge -p '{"metadata":{"finalizers":[]}}' || true
    done < <(oc_cmd get "$kind" -n "$namespace" -o name --ignore-not-found 2>/dev/null || true)
  done
}

remove_compliance_finalizers() {
  local namespace="$1"
  local resource
  local name

  if ! oc_cmd get ns "$namespace" >/dev/null 2>&1; then
    return 0
  fi

  for resource in \
    compliancescans.compliance.openshift.io \
    compliancesuites.compliance.openshift.io \
    profilebundles.compliance.openshift.io \
    scanbindings.compliance.openshift.io \
    tailoredprofiles.compliance.openshift.io; do
    while IFS= read -r name; do
      [[ -z "$name" ]] && continue
      oc_cmd patch "$name" -n "$namespace" --type=merge -p '{"metadata":{"finalizers":[]}}' || true
    done < <(oc_cmd get "$resource" -n "$namespace" -o name 2>/dev/null || true)
  done
}

delete_compliance_resources() {
  local namespace="$1"
  local resource

  if ! oc_cmd get ns "$namespace" >/dev/null 2>&1; then
    return 0
  fi

  for resource in \
    compliancescans.compliance.openshift.io \
    compliancesuites.compliance.openshift.io \
    profilebundles.compliance.openshift.io \
    scanbindings.compliance.openshift.io \
    tailoredprofiles.compliance.openshift.io; do
    oc_cmd delete "$resource" --all -n "$namespace" --ignore-not-found --wait=false || true
  done
}

echo "Using kubeconfig: $KUBECONFIG"

echo "Deleting StackRox CRs from namespace $STACKROX_NS..."
oc_cmd delete securedcluster --all -n "$STACKROX_NS" --ignore-not-found || true
oc_cmd delete central --all -n "$STACKROX_NS" --ignore-not-found || true

echo "Removing StackRox CR finalizers if needed..."
remove_stackrox_finalizers "$STACKROX_NS"

echo "Uninstalling StackRox operator Helm release if present..."
if command -v helm >/dev/null 2>&1; then
  helm --kubeconfig "$KUBECONFIG" uninstall "$OPERATOR_RELEASE" -n "$OPERATOR_NS" || true
else
  echo "helm not found; deleting operator namespace directly"
fi

echo "Deleting StackRox namespaces..."
oc_cmd delete ns "$STACKROX_NS" "$OPERATOR_NS" --ignore-not-found || true

echo "Waiting for StackRox namespaces to disappear..."
for ns in "$STACKROX_NS" "$OPERATOR_NS"; do
  for i in $(seq 1 60); do
    if ! oc_cmd get ns "$ns" >/dev/null 2>&1; then
      echo "Namespace $ns deleted"
      break
    fi

    if [[ "$i" == "30" || "$i" == "60" ]]; then
      echo "Namespace $ns still exists; removing StackRox CR finalizers again..."
      remove_stackrox_finalizers "$ns"
    fi

    echo "Waiting for namespace $ns..."
    sleep 5
  done
done

echo "Deleting leftover StackRox PVCs if namespaces still exist..."
for ns in "$STACKROX_NS" "$OPERATOR_NS"; do
  if oc_cmd get ns "$ns" >/dev/null 2>&1; then
    oc_cmd delete pvc --all -n "$ns" --ignore-not-found || true
  fi
done

echo "Deleting leftover StackRox PVs with stackrox claim references..."
while IFS= read -r pv; do
  [[ -z "$pv" ]] && continue
  oc_cmd delete pv "$pv" || true
done < <(
  oc_cmd get pv \
    -o jsonpath='{range .items[?(@.spec.claimRef.namespace=="'"$STACKROX_NS"'")]}{.metadata.name}{"\n"}{end}' \
    2>/dev/null || true
)

if [[ "$DELETE_COMPLIANCE_OPERATOR" == "true" ]]; then
  echo "Removing Compliance Operator CR finalizers if needed..."
  remove_compliance_finalizers "$COMPLIANCE_NS"

  echo "Deleting Compliance Operator custom resources..."
  delete_compliance_resources "$COMPLIANCE_NS"

  echo "Deleting Compliance Operator namespace $COMPLIANCE_NS..."
  oc_cmd delete ns "$COMPLIANCE_NS" --ignore-not-found || true

  echo "Waiting for Compliance Operator namespace to disappear..."
  for i in $(seq 1 60); do
    if ! oc_cmd get ns "$COMPLIANCE_NS" >/dev/null 2>&1; then
      echo "Namespace $COMPLIANCE_NS deleted"
      break
    fi

    if [[ "$i" == "15" || "$i" == "30" || "$i" == "60" ]]; then
      echo "Namespace $COMPLIANCE_NS still exists; removing Compliance CR finalizers again..."
      remove_compliance_finalizers "$COMPLIANCE_NS"
      delete_compliance_resources "$COMPLIANCE_NS"
    fi

    echo "Waiting for namespace $COMPLIANCE_NS..."
    sleep 5
  done
else
  echo "Skipping Compliance Operator cleanup because DELETE_COMPLIANCE_OPERATOR=false"
fi

echo "Done."
