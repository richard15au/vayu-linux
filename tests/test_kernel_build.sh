#!/usr/bin/env bash
# Tests for config/kernel/vayu-server.fragment, scripts/setup-build-deps.sh and scripts/build-kernel.sh.
set -euo pipefail

REPO_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
FRAGMENT="$REPO_ROOT/config/kernel/vayu-server.fragment"
DEPS=(bash "$REPO_ROOT/scripts/setup-build-deps.sh")
BUILD=(bash "$REPO_ROOT/scripts/build-kernel.sh")

TMP_DIR=$(mktemp -d)
trap 'rm -rf "$TMP_DIR"' EXIT

# Stubs that record any attempt to run sudo or git during a dry run and fail loudly.
MOCK_BIN="$TMP_DIR/bin"
mkdir -p "$MOCK_BIN"
for stub in sudo git; do
  cat > "$MOCK_BIN/$stub" <<MOCK
#!/usr/bin/env bash
if [[ -n "\${MOCK_CMD_LOG:-}" ]]; then printf '$stub %s\n' "\$*" >> "\$MOCK_CMD_LOG"; fi
exit 1
MOCK
done
chmod +x "$MOCK_BIN/sudo" "$MOCK_BIN/git"

passed=0
fail() { printf 'FAIL: %s\n' "$*" >&2; exit 1; }
ok() { passed=$((passed + 1)); printf 'ok - %s\n' "$1"; }

# a) the Kconfig fragment is well formed and covers the server requirements.
[[ -f "$FRAGMENT" ]] || fail "missing config/kernel/vayu-server.fragment"

CONFIG_LINE_RE='^CONFIG_[A-Za-z0-9_]+=([ymn]|0x[0-9a-fA-F]+|-?[0-9]+|".*")$'
lineno=0
while IFS= read -r line || [[ -n "$line" ]]; do
  lineno=$((lineno + 1))
  if [[ -z "$line" || "$line" == \#* ]]; then
    continue
  fi
  [[ "$line" =~ $CONFIG_LINE_RE ]] || fail "malformed Kconfig line $lineno: $line"
done < "$FRAGMENT"

REQUIRED_ENTRIES=(
  # containers / Docker
  CONFIG_NAMESPACES=y CONFIG_NET_NS=y CONFIG_PID_NS=y CONFIG_IPC_NS=y CONFIG_UTS_NS=y
  CONFIG_USER_NS=y CONFIG_CGROUPS=y CONFIG_CGROUP_CPUACCT=y CONFIG_CGROUP_DEVICE=y
  CONFIG_CGROUP_FREEZER=y CONFIG_CGROUP_PIDS=y CONFIG_CGROUP_SCHED=y CONFIG_MEMCG=y
  CONFIG_BLK_CGROUP=y CONFIG_OVERLAY_FS=y CONFIG_VETH=y CONFIG_BRIDGE=y
  CONFIG_BRIDGE_NETFILTER=y CONFIG_IP_NF_IPTABLES=y CONFIG_IP_NF_FILTER=y
  CONFIG_IP_NF_NAT=y CONFIG_IP_NF_TARGET_MASQUERADE=y CONFIG_NF_TABLES=y
  CONFIG_NF_CONNTRACK=y CONFIG_NETFILTER_XT_MATCH_ADDRTYPE=y
  CONFIG_NETFILTER_XT_MATCH_CONNTRACK=y CONFIG_SECCOMP=y CONFIG_SECCOMP_FILTER=y
  CONFIG_POSIX_MQUEUE=y CONFIG_KEYS=y
  # USB gadget Ethernet
  CONFIG_USB_GADGET=y CONFIG_USB_CONFIGFS=y CONFIG_USB_CONFIGFS_ECM=y
  CONFIG_USB_CONFIGFS_NCM=y CONFIG_USB_CONFIGFS_RNDIS=y
  # UFS / ext4
  CONFIG_SCSI_UFSHCD=y CONFIG_SCSI_UFSHCD_PLATFORM=y CONFIG_SCSI_UFSHCD_QCOM=y
  CONFIG_EXT4_FS=y
  # Wi-Fi
  CONFIG_ATH10K=m CONFIG_ATH10K_SNOC=m
  # PMIC / battery
  CONFIG_BATTERY_QCOM_FG=m CONFIG_CHARGER_QCOM_SMBB=m
  # crash logs
  CONFIG_PSTORE=y CONFIG_PSTORE_RAM=y
)
for entry in "${REQUIRED_ENTRIES[@]}"; do
  grep -qxF "$entry" "$FRAGMENT" || fail "vayu-server.fragment is missing $entry"
done
ok "vayu-server.fragment is well formed and covers the server requirements"

# b) setup-build-deps.sh --dry-run prints the apt-get commands without calling sudo.
DEPS_LOG="$TMP_DIR/deps-dry-run.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_CMD_LOG="$TMP_DIR/deps-cmds.log" \
     "${DEPS[@]}" --dry-run >"$DEPS_LOG" 2>&1; then
  cat "$DEPS_LOG" >&2
  fail "setup-build-deps.sh --dry-run failed"
fi
grep -q 'apt-get update' "$DEPS_LOG" || fail "dry run did not print the apt-get update command"
grep -q 'apt-get install -y --no-install-recommends' "$DEPS_LOG" || fail "dry run did not print the apt-get install command"
for pkg in build-essential device-tree-compiler bc libssl-dev lz4 zstd; do
  grep -qw "$pkg" "$DEPS_LOG" || fail "dry run does not install $pkg"
done
[[ ! -e "$TMP_DIR/deps-cmds.log" ]] || fail "setup-build-deps.sh --dry-run must not run sudo"
ok "setup-build-deps.sh --dry-run prints the apt-get commands"

# c) build-kernel.sh --dry-run resolves the defaults without cloning or compiling.
BUILD_LOG="$TMP_DIR/build-dry-run.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_CMD_LOG="$TMP_DIR/build-cmds.log" \
     "${BUILD[@]}" --dry-run >"$BUILD_LOG" 2>&1; then
  cat "$BUILD_LOG" >&2
  fail "build-kernel.sh --dry-run failed"
fi
grep -qF 'repo:   https://gitlab.postmarketos.org/soc/qualcomm-sm8150/linux.git' "$BUILD_LOG" \
  || fail "dry run did not resolve the default kernel repo"
grep -qF 'branch: v7.0.0-sm8150' "$BUILD_LOG" || fail "dry run did not resolve the default branch v7.0.0-sm8150"
grep -qF 'source: ' "$BUILD_LOG" || fail "dry run did not print the source dir"
grep -qF 'out:    ' "$BUILD_LOG" || fail "dry run did not print the out dir"
grep -qE 'jobs: +[0-9]+' "$BUILD_LOG" || fail "dry run did not print the job count"
grep -qE 'arch: +arm64' "$BUILD_LOG" || fail "dry run did not print ARCH=arm64"
grep -q 'vayu-server.fragment' "$BUILD_LOG" || fail "dry run did not plan the fragment merge"
grep -q 'Image.gz qcom/sm8150-xiaomi-vayu-tianma.dtb qcom/sm8150-xiaomi-vayu-huaxing.dtb modules' "$BUILD_LOG" || fail "dry run did not plan the kernel build"
[[ ! -e "$TMP_DIR/build-cmds.log" ]] || fail "build-kernel.sh --dry-run must not run git"
ok "build-kernel.sh --dry-run resolves the defaults"

# c2) build-kernel.sh --dry-run honours --branch, --jobs, --source-dir and --out-dir.
CUSTOM_OUT="$TMP_DIR/custom-out"
CUSTOM_SRC="$TMP_DIR/custom-src"
CUSTOM_LOG="$TMP_DIR/build-custom.log"
if ! PATH="$MOCK_BIN:$PATH" MOCK_CMD_LOG="$TMP_DIR/build-custom-cmds.log" \
     "${BUILD[@]}" --dry-run --branch vayu/test --jobs 3 \
     --source-dir "$CUSTOM_SRC" --out-dir "$CUSTOM_OUT" >"$CUSTOM_LOG" 2>&1; then
  cat "$CUSTOM_LOG" >&2
  fail "build-kernel.sh --dry-run failed with custom options"
fi
grep -qF 'branch: vayu/test' "$CUSTOM_LOG" || fail "dry run ignored --branch"
grep -qE 'jobs: +3$' "$CUSTOM_LOG" || fail "dry run ignored --jobs"
grep -qF "source: $CUSTOM_SRC" "$CUSTOM_LOG" || fail "dry run ignored --source-dir"
grep -qF "out:    $CUSTOM_OUT" "$CUSTOM_LOG" || fail "dry run ignored --out-dir"
grep -qF -- '--branch vayu/test' "$CUSTOM_LOG" || fail "dry run did not plan the custom branch clone"
grep -qF -- '-j3 Image.gz qcom/sm8150-xiaomi-vayu-tianma.dtb qcom/sm8150-xiaomi-vayu-huaxing.dtb modules' "$CUSTOM_LOG" || fail "dry run did not plan a -j3 build"
[[ ! -e "$CUSTOM_OUT" ]] || fail "build-kernel.sh --dry-run must not create the output directory"
[[ ! -e "$TMP_DIR/build-custom-cmds.log" ]] || fail "build-kernel.sh --dry-run must not run git"
ok "build-kernel.sh --dry-run honours --branch, --jobs, --source-dir and --out-dir"

# d) both scripts reject unknown arguments cleanly.
if "${BUILD[@]}" --bogus >"$TMP_DIR/unknown.log" 2>&1; then
  fail "build-kernel.sh should fail on an unknown argument"
fi
grep -q 'unknown argument: --bogus' "$TMP_DIR/unknown.log" || fail "build-kernel.sh should name the unknown argument"
ok "build-kernel.sh rejects unknown arguments"

if "${DEPS[@]}" --bogus >"$TMP_DIR/deps-unknown.log" 2>&1; then
  fail "setup-build-deps.sh should fail on an unknown argument"
fi
grep -q 'unknown argument: --bogus' "$TMP_DIR/deps-unknown.log" || fail "setup-build-deps.sh should name the unknown argument"
ok "setup-build-deps.sh rejects unknown arguments"

# d2) options without a value and invalid --jobs values are rejected.
for bad in "--branch" "--out-dir" "--jobs 0" "--jobs abc"; do
  # shellcheck disable=SC2086 # bad is intentionally word-split into arguments.
  if "${BUILD[@]}" $bad >"$TMP_DIR/bad-arg.log" 2>&1; then
    fail "build-kernel.sh should reject: $bad"
  fi
done
ok "build-kernel.sh rejects missing option values and invalid --jobs"

printf '\nall %d test cases passed\n' "$passed"
