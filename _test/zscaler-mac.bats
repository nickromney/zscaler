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
  # Create a mock az command
  mock_command "az" 0
  
  run ./zscaler-mac.sh --dry-run --azure-cli --profile
  [ "$status" -eq 0 ]
  [[ "$output" =~ \[DRY\ RUN\] ]]
  
  # Check that no actual changes were made
  [ ! -f "$HOME/.zscalerCerts/azure-cacert.pem" ]
  
  # Check that profile wasn't modified
  [ ! -s "$HOME/.zshrc" ]
}

# Tests for Azure CLI certificate bundle
@test "azure-cli creates certificate bundle in dry run" {
  # Create mock Azure CLI installation
  mkdir -p "$HOME/homebrew/Cellar/azure-cli/2.50.0/libexec/lib/python3.11/site-packages/certifi"
  echo "-----BEGIN CERTIFICATE-----" > "$HOME/homebrew/Cellar/azure-cli/2.50.0/libexec/lib/python3.11/site-packages/certifi/cacert.pem"
  echo "Mock CA Bundle" >> "$HOME/homebrew/Cellar/azure-cli/2.50.0/libexec/lib/python3.11/site-packages/certifi/cacert.pem" 
  echo "-----END CERTIFICATE-----" >> "$HOME/homebrew/Cellar/azure-cli/2.50.0/libexec/lib/python3.11/site-packages/certifi/cacert.pem"
  
  # Mock the find command to return our test path
  export HOMEBREW_PATHS=("$HOME/homebrew/Cellar/azure-cli")
  
  run ./zscaler-mac.sh --dry-run --azure-cli
  [ "$status" -eq 0 ]
  [[ "$output" =~ "Would execute" ]] || [[ "$output" =~ "certificate bundle created" ]]
}

@test "azure-cli works with real or mocked installation" {
  # This test will pass whether Azure CLI is installed or not
  run ./zscaler-mac.sh --dry-run --azure-cli
  
  # If Azure CLI is found, it should succeed
  if [[ "$output" =~ "Found Azure CLI Python" ]]; then
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Would execute" ]] || [[ "$output" =~ "certificate bundle created" ]]
  else
    # If not found, it should fail with appropriate message
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Could not find Azure CLI Python installation" ]]
  fi
}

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
