#!/usr/bin/env bats

load helpers/mocks

# Setup and teardown
setup() {
  setup_mocks
  
  # Set up test environment
  export HOME="$BATS_TEST_TMPDIR"
  export ZSCALER_DIR="$HOME/.zscalerCerts"
  
  # Create mock certificate directory with certificates
  mkdir -p "$ZSCALER_DIR"
  echo "-----BEGIN CERTIFICATE-----" > "$ZSCALER_DIR/ZscalerRootCertificate.crt"
  echo "Mock Zscaler Root Certificate" >> "$ZSCALER_DIR/ZscalerRootCertificate.crt"
  echo "-----END CERTIFICATE-----" >> "$ZSCALER_DIR/ZscalerRootCertificate.crt"
  
  echo "-----BEGIN CERTIFICATE-----" > "$ZSCALER_DIR/zscalerCAbundle.pem"
  echo "Mock Zscaler CA Bundle" >> "$ZSCALER_DIR/zscalerCAbundle.pem"
  echo "-----END CERTIFICATE-----" >> "$ZSCALER_DIR/zscalerCAbundle.pem"
  
  # Create mock shell profiles
  touch "$HOME/.zshrc"
  touch "$HOME/.bash_profile"
  touch "$HOME/.bashrc"
  
  # Change to the script directory
  cd "$BATS_TEST_DIRNAME/.." || exit 1
  
  # Source the script functions only (not main)
  # shellcheck disable=SC1091
  source ./zscaler-mac.sh --source
}

teardown() {
  teardown_mocks
}

# Tests for basic functionality
@test "script shows help with --help" {
  run ./zscaler-mac.sh --help
  [ "$status" -eq 0 ]  # Help exits with status 0
  [[ "$output" =~ "Usage:" ]]
  [[ "$output" =~ "--azure-cli" ]]
  [[ "$output" =~ "--profile" ]]
  [[ "$output" =~ "--dry-run" ]]
}

@test "script shows help with -h" {
  run ./zscaler-mac.sh -h
  [ "$status" -eq 0 ]  # Help exits with status 0
  [[ "$output" =~ "Usage:" ]]
}

# Tests for certificate validation
@test "script warns in dry-run when certificate directory doesn't exist" {
  rm -rf "$ZSCALER_DIR"
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]  # Should succeed in dry-run mode
  [[ "$output" =~ \[DRY\ RUN\]\ Warning:\ Zscaler\ directory\ not\ found ]]
}

@test "script warns in dry-run when certificates are missing" {
  rm -f "$ZSCALER_DIR/ZscalerRootCertificate.crt"
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]  # Should succeed in dry-run mode
  [[ "$output" =~ \[DRY\ RUN\]\ Warning:\ Zscaler\ certificate\ not\ found ]]
}

@test "script fails when certificate directory doesn't exist (not dry-run)" {
  rm -rf "$ZSCALER_DIR"
  run ./zscaler-mac.sh --profile
  [ "$status" -eq 1 ]
  [[ "$output" =~ "Error: Zscaler directory not found" ]]
}

@test "script fails when certificates are missing (not dry-run)" {
  rm -f "$ZSCALER_DIR/ZscalerRootCertificate.crt"
  run ./zscaler-mac.sh --profile
  [ "$status" -eq 1 ]
  [[ "$output" =~ "Error: Zscaler certificate not found" ]]
}

@test "profile update fails when the CA bundle is missing (not dry-run)" {
  rm -f "$ZSCALER_DIR/zscalerCAbundle.pem"
  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 1 ]
  [[ "$output" == *"Error: Zscaler CA bundle not found at: $ZSCALER_DIR/zscalerCAbundle.pem"* ]]
  [ ! -s "$HOME/.zshrc" ]
}

@test "profile update warns in dry-run when the CA bundle is missing" {
  rm -f "$ZSCALER_DIR/zscalerCAbundle.pem"
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]
  [[ "$output" == *"[DRY RUN] Warning: Zscaler CA bundle not found"* ]]
}

@test "azure-cli alone does not need the CA bundle" {
  local script certifi="$HOME/opt/homebrew/Caskroom/azure-cli/2.94.1/libexec/lib/python3.14/site-packages/certifi"
  script="$(script_with_test_homebrew)"
  mkdir -p "$certifi"
  echo "Mock CA Bundle" > "$certifi/cacert.pem"
  rm -f "$ZSCALER_DIR/zscalerCAbundle.pem"

  run "$script" --azure-cli
  [ "$status" -eq 0 ]
}

# Tests for dry run mode
@test "dry run mode doesn't make changes" {
  local script
  script="$(script_with_test_homebrew)"
  make_azure_cli opt/homebrew/Caskroom 2.94.1 "Mock CA Bundle"

  run env SHELL="/bin/zsh" "$script" --dry-run --azure-cli --profile
  [ "$status" -eq 0 ]
  [[ "$output" == *"[DRY RUN] Would execute: cp $HOME/opt/homebrew/Caskroom/"* ]]
  [[ "$output" == *"[DRY RUN] Added environment variable REQUESTS_CA_BUNDLE"* ]]
  
  # Check that no actual changes were made
  [ ! -f "$HOME/.zscalerCerts/azure-cacert.pem" ]
  
  # Check that profile wasn't modified
  [ ! -s "$HOME/.zshrc" ]
}

# Tests for Azure CLI certificate bundle
# Copy the script with its Homebrew prefixes moved under $HOME, so the result
# does not depend on whether azure-cli is installed on this machine.
script_with_test_homebrew() {
  local copy="$BATS_TEST_TMPDIR/zscaler-mac.sh"
  sed -e "s#\"/opt/homebrew/#\"$HOME/opt/homebrew/#g" -e "s#\"/usr/local/#\"$HOME/usr/local/#g" ./zscaler-mac.sh > "$copy"
  chmod +x "$copy"
  echo "$copy"
}

@test "azure-cli finds the Homebrew cask installation" {
  local script prefix certifi
  script="$(script_with_test_homebrew)"

  for prefix in opt/homebrew usr/local; do
    certifi="$HOME/$prefix/Caskroom/azure-cli/2.94.1/libexec/lib/python3.14/site-packages/certifi"
    mkdir -p "$certifi"
    echo "Mock CA Bundle" > "$certifi/cacert.pem"

    run "$script" --azure-cli
    [ "$status" -eq 0 ]
    [[ "$output" == *"Found Azure CLI Python at: $HOME/$prefix/Caskroom/"* ]]
    grep -qF "Mock CA Bundle" "$ZSCALER_DIR/azure-cacert.pem"
    grep -qF "Mock Zscaler Root Certificate" "$ZSCALER_DIR/azure-cacert.pem"

    rm -rf "${HOME:?}/$prefix"
  done
}

# Make an Azure CLI installation under $HOME: <Homebrew folder> <version> <bundle text>
make_azure_cli() {
  local certifi="$HOME/$1/azure-cli/$2/libexec/lib/python3.14/site-packages/certifi"
  mkdir -p "$certifi"
  [ -z "$3" ] || echo "$3" > "$certifi/cacert.pem"
}

@test "azure-cli passes over installations without a usable bundle" {
  local script broken
  script="$(script_with_test_homebrew)"

  for broken in opt/homebrew/Caskroom usr/local/Caskroom opt/homebrew/Cellar; do
    make_azure_cli "$broken" 2.99.0 ""                       # no bundle
    make_azure_cli "$broken" 2.98.0 "unreadable"
    chmod 000 "$HOME/$broken/azure-cli/2.98.0/libexec/lib/python3.14/site-packages/certifi/cacert.pem"
    make_azure_cli "$broken" 2.97.0 ""
    : > "$HOME/$broken/azure-cli/2.97.0/libexec/lib/python3.14/site-packages/certifi/cacert.pem"
    mkdir -p "$HOME/$broken/azure-cli/2.96.0/libexec/lib/python3.14/site-packages/pip/_vendor/certifi"
    echo "pip's own" > "$HOME/$broken/azure-cli/2.96.0/libexec/lib/python3.14/site-packages/pip/_vendor/certifi/cacert.pem"
  done
  run "$script" --azure-cli
  [ "$status" -eq 1 ]
  [[ "$output" == *"Could not find Azure CLI Python installation with a certificate bundle"* ]]
  [ ! -e "$ZSCALER_DIR/azure-cacert.pem" ]

  make_azure_cli usr/local/Cellar 2.50.0 "last place"
  run "$script" --azure-cli
  [ "$status" -eq 0 ]
  grep -qx "last place" "$ZSCALER_DIR/azure-cacert.pem"

  # the same location as the broken ones, and an older version than them
  make_azure_cli opt/homebrew/Cellar 2.9.0 "beside broken ones"
  run "$script" --azure-cli
  [ "$status" -eq 0 ]
  grep -qx "beside broken ones" "$ZSCALER_DIR/azure-cacert.pem"
}

@test "azure-cli uses the newest version, and the cask before the old formula" {
  local script
  script="$(script_with_test_homebrew)"
  make_azure_cli opt/homebrew/Cellar 2.90.0 "formula"
  make_azure_cli opt/homebrew/Caskroom 2.94.1 "cask 2.94.1"
  make_azure_cli opt/homebrew/Caskroom 2.100.0 "cask 2.100.0"

  run "$script" --azure-cli
  [ "$status" -eq 0 ]
  [[ "$output" == *"Found Azure CLI Python at: $HOME/opt/homebrew/Caskroom/azure-cli/2.100.0/libexec/lib/python3.14"* ]]
  grep -qx "cask 2.100.0" "$ZSCALER_DIR/azure-cacert.pem"
}

@test "running twice changes nothing the second time" {
  local script
  script="$(script_with_test_homebrew)"
  make_azure_cli opt/homebrew/Caskroom 2.94.1 "Mock CA Bundle"

  run env SHELL="/bin/zsh" "$script" --azure-cli --profile
  [ "$status" -eq 0 ]
  grep -qx "export REQUESTS_CA_BUNDLE=$ZSCALER_DIR/azure-cacert.pem" "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$HOME/first-profile"
  cp "$ZSCALER_DIR/azure-cacert.pem" "$HOME/first-bundle"

  run env SHELL="/bin/zsh" "$script" --azure-cli --profile
  [ "$status" -eq 0 ]
  cmp "$HOME/.zshrc" "$HOME/first-profile"
  cmp "$ZSCALER_DIR/azure-cacert.pem" "$HOME/first-bundle"
}

@test "azure-cli fails when the bundle cannot be copied or appended to" {
  local script certifi="$HOME/opt/homebrew/Caskroom/azure-cli/2.94.1/libexec/lib/python3.14/site-packages/certifi"
  script="$(script_with_test_homebrew)"
  mkdir -p "$certifi"
  echo "Mock CA Bundle" > "$certifi/cacert.pem"
  touch "$ZSCALER_DIR/azure-cacert.pem"
  chmod 444 "$ZSCALER_DIR/azure-cacert.pem"

  # cp fails
  run env SHELL="/bin/zsh" "$script" --azure-cli --profile
  [ "$status" -eq 1 ]
  [[ "$output" != *"Certificate bundle created"* ]]
  [ ! -s "$HOME/.zshrc" ]

  # cp succeeds, the first append fails
  mock_command "cp" 0
  run "$script" --azure-cli
  [ "$status" -eq 1 ]
  [[ "$output" != *"Certificate bundle created"* ]]

  # the certificate cannot be read, so appending it fails
  rm -f "$MOCK_BIN_DIR/cp" "$ZSCALER_DIR/azure-cacert.pem"
  chmod 000 "$ZSCALER_DIR/ZscalerRootCertificate.crt"
  run "$script" --azure-cli
  [ "$status" -eq 1 ]
  [[ "$output" != *"Certificate bundle created"* ]]
}

@test "profile update fails when the profile cannot be written" {
  chmod 444 "$HOME/.zshrc"
  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 1 ]
  [[ "$output" != *"Added environment variable"* ]]
}

# Tests for profile updates
@test "profile update adds environment variables in dry run" {
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Added environment variable SSL_CERT_FILE" ]]
  [[ "$output" =~ "Added environment variable CURL_CA_BUNDLE" ]]
  [[ "$output" =~ "Added environment variable NODE_EXTRA_CA_CERTS" ]]
}

@test "profile update detects zsh shell" {
  # shellcheck disable=SC2030
  export SHELL="/bin/zsh"
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]
  [[ "$output" =~ \.zshrc ]]
}

@test "profile update detects bash shell" {
  # shellcheck disable=SC2031
  export SHELL="/bin/bash"
  # Shell profile already created in setup as $HOME/.bash_profile
  
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]
  [[ "$output" =~ \.bash_profile ]]
}

@test "profile update treats shell metacharacters in paths as literal text" {
  local marker="$BATS_TEST_TMPDIR/eval-marker"
  local injected_home="$BATS_TEST_TMPDIR/home'; touch $marker; #"

  mkdir -p "$injected_home/.zscalerCerts"
  printf "%s\n" "-----BEGIN CERTIFICATE-----" "Mock Zscaler Root Certificate" "-----END CERTIFICATE-----" > "$injected_home/.zscalerCerts/ZscalerRootCertificate.crt"
  cp "$ZSCALER_DIR/zscalerCAbundle.pem" "$injected_home/.zscalerCerts/"
  touch "$injected_home/.zshrc"

  run env HOME="$injected_home" SHELL="/bin/zsh" ./zscaler-mac.sh --profile

  [ "$status" -eq 0 ]
  [ ! -e "$marker" ]
  grep -qF "export SSL_CERT_FILE=" "$injected_home/.zshrc"
}

@test "profile update sets GIT_SSL_CAINFO to the CA bundle" {
  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  grep -qxF "export GIT_SSL_CAINFO=$ZSCALER_DIR/zscalerCAbundle.pem" "$HOME/.zshrc"
}

@test "profile update keeps the last line of a profile without a final newline" {
  printf 'alias x=y' > "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$HOME/original-profile"

  run env SHELL="/bin/zsh" ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]
  cmp "$HOME/.zshrc" "$HOME/original-profile"

  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  grep -qxF "alias x=y" "$HOME/.zshrc"
  grep -qxF "export SSL_CERT_FILE=$ZSCALER_DIR/zscalerCAbundle.pem" "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$HOME/first-profile"

  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  cmp "$HOME/.zshrc" "$HOME/first-profile"
}

@test "profile update changes nothing when every variable is set and there is no final newline" {
  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  printf 'alias x=y' >> "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$HOME/first-profile"

  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  cmp "$HOME/.zshrc" "$HOME/first-profile"
}

@test "profile update is not fooled by comments or longer variable names" {
  local script name
  script="$(script_with_test_homebrew)"
  make_azure_cli opt/homebrew/Caskroom 2.94.1 "Mock CA Bundle"
  for name in SSL_CERT_FILE REQUESTS_CA_BUNDLE; do
    printf '%s\n' "# export $name=/old" "  #export $name=/old" "export NIX_$name=/n"
  done > "$HOME/.zshrc"

  run env SHELL="/bin/zsh" "$script" --azure-cli --profile
  [ "$status" -eq 0 ]
  grep -qxF "export SSL_CERT_FILE=$ZSCALER_DIR/zscalerCAbundle.pem" "$HOME/.zshrc"
  grep -qxF "export REQUESTS_CA_BUNDLE=$ZSCALER_DIR/azure-cacert.pem" "$HOME/.zshrc"
}

@test "profile update leaves variables that are already set" {
  local line
  for line in 'SSL_CERT_FILE=/a' '  export SSL_CERT_FILE=/a' '[ -d x ] && export SSL_CERT_FILE=/a'; do
    printf '%s\n' "$line" > "$HOME/.zshrc"
    run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
    [ "$status" -eq 0 ]
    [[ "$output" == *"Environment variable SSL_CERT_FILE already exists"* ]]
    [ "$(grep -cF "SSL_CERT_FILE=" "$HOME/.zshrc")" -eq 1 ]
  done
}

@test "profile update ignores a variable named in a comment at the end of a line" {
  local line
  for line in 'alias a=b # was export SSL_CERT_FILE=/old' "alias a='b # c' # don't export SSL_CERT_FILE=/old" \
    'export A=${B#x} # was export SSL_CERT_FILE=/old' 'A=a#b # was export SSL_CERT_FILE=/old' \
    ': $# # was export SSL_CERT_FILE=/old' 'A=a\ #b # was export SSL_CERT_FILE=/old' \
    "A='b'#c # was export SSL_CERT_FILE=/old" 'A=b;# was export SSL_CERT_FILE=/old' \
    'A="$(echo b)" # was export SSL_CERT_FILE=/old' 'A="$B ${C}" # was export SSL_CERT_FILE=/old' \
    "A=\$'b\\' # c' # was export SSL_CERT_FILE=/old" 'A="b$" # was export SSL_CERT_FILE=/old'; do
    printf '%s\n' "$line" > "$HOME/.zshrc"
    run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
    [ "$status" -eq 0 ]
    grep -qxF "$line" "$HOME/.zshrc"
    grep -qxF "export SSL_CERT_FILE=$ZSCALER_DIR/zscalerCAbundle.pem" "$HOME/.zshrc"
  done
}

@test "profile update leaves variables set on a line which also has a # or a comment" {
  local line
  for line in 'export SSL_CERT_FILE=/a # note' "PS1='a # '; export SSL_CERT_FILE=/a" \
    'PS1="a \" # "; export SSL_CERT_FILE=/a' 'echo $# ; export SSL_CERT_FILE=/a' \
    'A="$(echo "b # c")"; export SSL_CERT_FILE=/a' 'A="`echo "b # c"`"; export SSL_CERT_FILE=/a' \
    'A="${B:-"b # c"}"; export SSL_CERT_FILE=/a' 'A=${B:-b # c}; export SSL_CERT_FILE=/a' \
    "A=\$'b\\' # c'; export SSL_CERT_FILE=/a"; do
    printf '%s\n' "$line" > "$HOME/.zshrc"
    run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
    [ "$status" -eq 0 ]
    [[ "$output" == *"Environment variable SSL_CERT_FILE already exists"* ]]
    [ "$(grep -cF "SSL_CERT_FILE=" "$HOME/.zshrc")" -eq 1 ]
  done
}

@test "profile update is safe to repeat when the profile holds a NUL byte" {
  printf 'alias x=y\n\000' > "$HOME/.zshrc"

  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  grep -aqxF "export SSL_CERT_FILE=$ZSCALER_DIR/zscalerCAbundle.pem" "$HOME/.zshrc"
  cp "$HOME/.zshrc" "$HOME/first-profile"

  run env SHELL="/bin/zsh" ./zscaler-mac.sh --profile
  [ "$status" -eq 0 ]
  cmp "$HOME/.zshrc" "$HOME/first-profile"
}

# Integration tests
@test "script completes successfully with profile option in dry run" {
  run ./zscaler-mac.sh --dry-run --profile
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Added environment variable" ]] || [[ "$output" =~ "Would execute" ]]
}

@test "script handles no action options" {
  run ./zscaler-mac.sh
  [ "$status" -eq 0 ]  # Now exits with 0 even on errors
  [[ "$output" =~ "Usage:" ]]
}

# Tests for error handling
@test "script handles invalid options" {
  run ./zscaler-mac.sh --invalid-option
  [ "$status" -eq 0 ]  # Now exits with 0 even on errors
  [[ "$output" =~ "Unknown option" ]]
}

# Tests for the pre-commit hook
# Run with /bin/bash: on macOS that is Bash 3.2, where an empty array counts as unset
@test "pre-commit hook accepts a commit without shell scripts" {
  mock_command "shellcheck"

  run env -u ZSCALER_SKIP_HOOKS /bin/bash scripts/hooks/check-staged-shell.sh --execute _test/zscaler-mac.bats
  [ "$status" -eq 0 ]
  [[ "$output" == *"0 blocking shell file(s), 1 advisory test file(s)"* ]]

  run env -u ZSCALER_SKIP_HOOKS /bin/bash scripts/hooks/check-staged-shell.sh --execute
  [ "$status" -eq 0 ]
  [[ "$output" == *"no staged shell files"* ]]
}

@test "pre-commit hook still fails on shellcheck findings in a script" {
  mock_command "shellcheck" 1

  run env -u ZSCALER_SKIP_HOOKS /bin/bash scripts/hooks/check-staged-shell.sh --execute zscaler-mac.sh
  [ "$status" -eq 1 ]
  [[ "$output" == *"zscaler-mac.sh: fix shellcheck findings before committing"* ]]
}

# Tests for the pre-push gate
@test "pre-push gate runs the tests when advisory shellcheck has findings" {
  local repo="$BATS_TEST_TMPDIR/repo"
  mkdir -p "$repo/_test"
  cp -R scripts zscaler-mac.sh "$repo/"
  touch "$repo/_test/example.bats"
  printf '#!/bin/sh\necho "suite ran"\nexit 1\n' > "$repo/_test/run_tests.sh"
  # Stub shellcheck: clean for the script, findings for the test files
  # shellcheck disable=SC2016
  printf '#!/bin/sh\n[ "$1" = zscaler-mac.sh ]\n' > "$MOCK_BIN_DIR/shellcheck"
  chmod +x "$repo/_test/run_tests.sh" "$MOCK_BIN_DIR/shellcheck"

  run env -u ZSCALER_LOCAL_CI_IN_PROGRESS -u ZSCALER_SKIP_HOOKS "$repo/scripts/hooks/run-local-ci.sh" --execute
  [ "$status" -eq 1 ]
  [[ "$output" == *"findings are advisory"* ]]
  [[ "$output" == *"suite ran"* ]]
  [[ "$output" == *"pre-push gate failed: ./_test/run_tests.sh"* ]]
}
