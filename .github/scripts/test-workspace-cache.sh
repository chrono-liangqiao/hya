#!/usr/bin/env bash
# Local, disposable main -> PR test. Requires GNU tar, zstd, git, Python and Cargo.
set -euo pipefail
script="$(git rev-parse --show-toplevel)/.github/scripts/workspace_cache.py"
lab=$(mktemp -d)
trap 'rm -rf -- "$lab"' EXIT
mkdir -p "$lab/src" "$lab/tmp"
cd "$lab/src"
export RUNNER_TEMP="$lab/tmp" GITHUB_OUTPUT="$lab/output" CARGO_TARGET_DIR="$PWD/target"
export CARGO_INCREMENTAL=0 GITHUB_REF=refs/heads/main MATCHED_KEY=
unset RUSTC_WORKSPACE_WRAPPER RUSTC_WRAPPER
export CARGO_TERM_COLOR=never
git init -q -b main
git config user.email ci@example.invalid
git config user.name CI
printf '[workspace]\nmembers=["backend","engine","api"]\nresolver="3"\n' > Cargo.toml
for crate in backend engine api; do
  mkdir -p "$crate/src"
  printf '[package]\nname="hya-%s"\nversion="0.1.0"\nedition="2021"\n' "$crate" > "$crate/Cargo.toml"
  echo 'pub fn value() -> u8 { 1 }' > "$crate/src/lib.rs"
done
mkdir -p proto/hya/{v2,relay/v1}
touch proto/hya/v2/{one,two}.proto proto/hya/relay/v1/relay.proto
cat > engine/build.rs <<'EOF'
fn main() {
    println!("cargo:rerun-if-changed=../proto/hya/v2");
    println!("cargo:rerun-if-changed=../proto/hya/relay/v1");
    let count = std::fs::read_dir("../proto/hya/v2").unwrap().count();
    println!("cargo:rustc-env=SCHEMA_COUNT={count}");
}
EOF
echo 'pub fn value() -> u8 { env!("SCHEMA_COUNT").parse().unwrap() }' > engine/src/lib.rs
cat >> backend/Cargo.toml <<'EOF'
[[bin]]
name="hya"
path="src/main.rs"
[dependencies]
hya-engine={path="../engine"}
hya-api={path="../api"}
EOF
echo 'fn main() { println!("{}", hya_api::value()+hya_engine::value()); }' > backend/src/main.rs
echo /target > .gitignore
cargo generate-lockfile --offline
git add .
git commit -qm 'test: seed main'
build() {
  cargo build --offline --locked --workspace --bins --lib
  cargo test --offline --locked --no-run -p hya-backend --lib
  cargo test --offline --locked --no-run --workspace
}
python3 "$script" prepare
build
python3 "$script" snapshot
test "$(target/debug/hya)" = 3
cache="$RUNNER_TEMP/hya-workspace"
test -f "$cache/debug/libhya_engine.rlib"
test ! -e "$cache/debug/hya"
test ! -e "$cache/debug/libhya_backend.rlib"
tar --format=posix -I zstd -C "$RUNNER_TEMP" -cf "$lab/cache.tar.zst" hya-workspace
mv target "$lab/original"
mv "$cache" "$lab/saved"
export GITHUB_REF=refs/pull/1/merge
python3 "$script" prepare
grep -q 'registry_only=false' "$GITHUB_OUTPUT"
test ! -e target
tar -I zstd -C "$RUNNER_TEMP" -xf "$lab/cache.tar.zst"
echo 'pub fn value() -> u8 { 2 }' > api/src/lib.rs
git add api/src/lib.rs
git commit -qm 'test: change API only'
git ls-files -z | xargs -0 touch
touch proto/hya/{v2,relay/v1}
export MATCHED_KEY=local-main
python3 "$script" prepare
build 2>&1 | tee "$lab/pr.log"
grep -q 'Compiling hya-api' "$lab/pr.log"
grep -q 'Compiling hya-backend' "$lab/pr.log"
if grep -q 'Compiling hya-engine' "$lab/pr.log"; then exit 1; fi
test "$(target/debug/hya)" = 4

# No surviving file changes on deletion. The directory must invalidate the build.
mv target "$lab/first-pr"
tar -I zstd -C "$RUNNER_TEMP" -xf "$lab/cache.tar.zst"
git rm -q proto/hya/v2/two.proto
git commit -qm 'test: delete one schema'
git ls-files -z | xargs -0 touch
touch proto/hya/{v2,relay/v1}
python3 "$script" prepare | tee "$lab/deletion.log"
grep -q 'Restored schema directory timestamps: 1/2' "$lab/deletion.log"
build 2>&1 | tee "$lab/updated.log"
grep -q 'Compiling hya-engine' "$lab/updated.log"
test "$(target/debug/hya)" = 3
echo 'PASS: unchanged schema directories reused, deletion detected, backend rebuilt'
