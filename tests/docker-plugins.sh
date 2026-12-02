#!/bin/bash
set -euo pipefail

repo_dir=$(cd "$(dirname "$0")/.." && pwd)
test_dir=$(mktemp -d)
trap 'rm -rf "$test_dir"' EXIT
export HOME="$test_dir/home"
export DOCKER_CONFIG="$test_dir/docker config"
export TEST_BREW_PREFIX="$test_dir/brew prefix"
export TEST_BREW_LOG="$test_dir/brew.log"
export PATH="$test_dir/bin:/usr/bin:/bin"
mkdir -p "$HOME/.oh-my-zsh" "$test_dir/bin" "$TEST_BREW_PREFIX/lib/docker/cli-plugins"
touch "$HOME/.oh-my-zsh/oh-my-zsh.sh"
cat > "$test_dir/bin/brew" <<'STUB'
#!/bin/bash
case "$1" in
  shellenv) ;;
  --prefix) printf '%s\n' "$TEST_BREW_PREFIX" ;;
  install)
    [[ "$NONINTERACTIVE" == 1 && "$HOMEBREW_NO_INSTALL_UPGRADE" == 1 ]] || exit 1
    printf '%s\n' "$@" > "$TEST_BREW_LOG"
    ;;
  *) exit 1 ;;
esac
STUB
cat > "$test_dir/bin/docker" <<'STUB'
#!/bin/bash
[[ "$2" == version && -x "$DOCKER_CONFIG/cli-plugins/docker-$1" ]]
STUB
touch "$test_dir/bin/devbox"
chmod +x "$test_dir/bin/"*
for plugin in docker-compose docker-buildx; do
  touch "$TEST_BREW_PREFIX/lib/docker/cli-plugins/$plugin"
  chmod +x "$TEST_BREW_PREFIX/lib/docker/cli-plugins/$plugin"
done

apply() { /bin/bash "$repo_dir/bootstrap.sh" --apply </dev/null; }
apply
links=("$DOCKER_CONFIG/cli-plugins/docker-compose" "$DOCKER_CONFIG/cli-plugins/docker-buildx")
for link in "${links[@]}"; do
  [[ $(readlink "$link") == "$TEST_BREW_PREFIX/lib/docker/cli-plugins/${link##*/}" ]]
  grep -qx "${link##*/}" "$TEST_BREW_LOG"
done
before=$(stat -f '%i' "${links[@]}")
apply
[[ $(stat -f '%i' "${links[@]}") == "$before" ]]
[[ ! -e "$HOME/.docker" ]]

rm "${links[1]}"
ln -s "$test_dir/missing" "${links[1]}"
if apply > "$test_dir/conflict.log" 2>&1; then
  echo 'Expected bootstrap to reject existing conflicting plugin' >&2
  exit 1
fi
grep -Fq 'Existing Docker plugin needs review:' "$test_dir/conflict.log"
[[ $(readlink "${links[1]}") == "$test_dir/missing" ]]
echo 'Docker plugin provisioning tests passed.'
