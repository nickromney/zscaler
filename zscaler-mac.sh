#!/bin/bash

# Constants and flags
DRY_RUN=0
INSTALL_AZURE=0
UPDATE_PROFILE=0

# Zscaler paths
ZSCALER_DIR="$HOME/.zscalerCerts"
ZSCALER_CERT="$ZSCALER_DIR/ZscalerRootCertificate.crt"
ZSCALER_BUNDLE="$ZSCALER_DIR/zscalerCAbundle.pem"
AZURE_BUNDLE="$ZSCALER_DIR/azure-cacert.pem"

# Environment variable names and descriptions
# Note: REQUESTS_CA_BUNDLE is handled separately for Azure CLI
ENV_NAMES=(
  "SSL_CERT_FILE"
  "CURL_CA_BUNDLE"
  "NODE_EXTRA_CA_CERTS"
  "GIT_SSL_CAINFO"
  "AWS_CA_BUNDLE"
)

# Check Zscaler setup
check_zscaler_setup() {
  if [ ! -d "$ZSCALER_DIR" ]; then
    if [[ $DRY_RUN -eq 1 ]]; then
      echo "[DRY RUN] Warning: Zscaler directory not found at: $ZSCALER_DIR"
      echo "[DRY RUN] In actual run, this would fail. Please ensure Zscaler certificates are installed."
      return 0
    else
      echo "Error: Zscaler directory not found at: $ZSCALER_DIR"
      echo "Please run the Zscaler certificate setup first"
      exit 1
    fi
  fi

  if [ ! -f "$ZSCALER_CERT" ]; then
    if [[ $DRY_RUN -eq 1 ]]; then
      echo "[DRY RUN] Warning: Zscaler certificate not found at: $ZSCALER_CERT"
      echo "[DRY RUN] In actual run, this would fail. Please ensure Zscaler certificates are installed."
      return 0
    else
      echo "Error: Zscaler certificate not found at: $ZSCALER_CERT"
      echo "Please run the Zscaler certificate setup first"
      exit 1
    fi
  fi

  # The exports written by --profile all point at this bundle
  if [[ $UPDATE_PROFILE -eq 1 ]] && [ ! -f "$ZSCALER_BUNDLE" ]; then
    if [[ $DRY_RUN -eq 1 ]]; then
      echo "[DRY RUN] Warning: Zscaler CA bundle not found at: $ZSCALER_BUNDLE"
      echo "[DRY RUN] In actual run, this would fail. Please ensure Zscaler certificates are installed."
      return 0
    else
      echo "Error: Zscaler CA bundle not found at: $ZSCALER_BUNDLE"
      echo "Please run the Zscaler certificate setup first"
      exit 1
    fi
  fi
}

usage() {
  echo "Usage: ${0} [-d|--dry-run] (-a|--azure-cli|-p|--profile)"
  echo ""
  echo "Options:"
  echo "  -a, --azure-cli     Install the certificate bundle for Azure CLI"
  echo "  -d, --dry-run       Show what would be done without making changes (runs even without certificates)"
  echo "  -h, --help          Show this help message"
  echo "  -p, --profile       Append environment variables to shell profile (~/.zshrc or ~/.bash_profile)"
  echo ""
  echo "At least one action (-a or -p) must be specified."
  echo ""
  echo "Examples:"
  echo "  ${0} --dry-run --azure-cli    # Preview Azure CLI cert installation"
  echo "  ${0} --dry-run --profile       # Preview shell profile changes"
  echo "  ${0} --azure-cli --profile     # Install Azure CLI cert and update profile"
  echo "  ${0} --profile                 # Only update shell profile"
  exit 0
}

# Check for source-only mode first
if [[ "$1" == "-s" ]] || [[ "$1" == "--source" ]]; then
  # Exit early when sourced for testing
  # shellcheck disable=SC2317
  return 0 2>/dev/null || exit 0
fi

# Process command line arguments
if [[ $# -eq 0 ]]; then
  DRY_RUN=1  # Force dry-run on error
  usage
fi

while [[ $# -gt 0 ]]; do
  case $1 in
  -a | --azure-cli)
    INSTALL_AZURE=1
    shift
    ;;
  -d | --dry-run)
    DRY_RUN=1
    shift
    ;;
  -h | --help)
    usage
    ;;
  -p | --profile)
    UPDATE_PROFILE=1
    shift
    ;;
  *)
    echo "Error: Unknown option: $1"
    DRY_RUN=1  # Force dry-run on error
    usage
    ;;
  esac
done

# Check if any action was specified
if [[ $INSTALL_AZURE -eq 0 ]] && [[ $UPDATE_PROFILE -eq 0 ]]; then
  echo "Error: No action specified."
  echo "You must specify at least one action: --azure-cli or --profile"
  echo ""
  DRY_RUN=1  # Force dry-run on error
  usage
fi

# Check Zscaler setup first, regardless of action
check_zscaler_setup

# Function to detect shell profile
detect_profile() {
  if [[ -n "$SHELL" ]]; then
    if [[ "$SHELL" == *"zsh"* ]] && [[ -f "$HOME/.zshrc" ]]; then
      echo "$HOME/.zshrc"
    elif [[ "$SHELL" == *"bash"* ]] && [[ -f "$HOME/.bash_profile" ]]; then
      echo "$HOME/.bash_profile"
    else
      echo ""
    fi
  else
    echo ""
  fi
}

# Quote a value so it can be safely pasted into a shell profile.
shell_quote() {
  printf "%q" "$1"
}

format_profile_export() {
  local env_var="$1"
  local value="$2"
  local quoted_value

  quoted_value=$(shell_quote "$value")
  printf "export %s=%s" "$env_var" "$quoted_value"
}

append_line() {
  local line="$1"
  local target="$2"
  local msg="${3:-}"

  if [[ $DRY_RUN -eq 1 ]]; then
    echo "[DRY RUN] Would append line to: $target"
    [[ -n "$msg" ]] && echo "[DRY RUN] $msg"
  else
    if ! printf "%s\n" "$line" >> "$target"; then
      echo "Error: Could not write to: $target"
      exit 1
    fi
    [[ -n "$msg" ]] && echo "$msg"
  fi
}

append_file() {
  local source="$1"
  local target="$2"
  local msg="$3"

  if [[ $DRY_RUN -eq 1 ]]; then
    echo "[DRY RUN] Would append file: $source -> $target"
    [[ -n "$msg" ]] && echo "[DRY RUN] $msg"
  else
    if ! cat "$source" >> "$target"; then
      echo "Error: Could not append $source to: $target"
      exit 1
    fi
    [[ -n "$msg" ]] && echo "$msg"
  fi
}

# Does the profile set this variable? Comments and longer names do not count.
profile_sets() {
  local env_var="$1"
  local profile="$2"

  # What may come before a comment: whole words, whose quotes are all closed.
  # A # inside a word does not start a comment. A line with nested quotes or brackets,
  # such as "$(echo "a")", is kept whole, so a variable set on it still counts.
  local plain="[^{}()\`\"'\\]*"
  local expansion="[$][{]${plain}[}]|\`${plain}\`"
  local single_quoted="'[^']*'|[$]'([^'\\]|\\\\.)*'"
  local double_quoted="\"([^\$\`\"\\]|\\\\.|[$][^({\`\"\\]|[$][(]${plain}[)]|$expansion)*[$]?\""
  local unquoted="[^[:space:];&|#\$\`\"'\\]|\\\\.|[$][^[:space:]{\`\"'\\]|$expansion"
  local before_comment="([[:space:];&|]|($unquoted|$single_quoted|$double_quoted)#*)*[[:space:];&|]"

  # Read bytes (LC_ALL=C, grep -a), as a profile may hold some that are not text
  LC_ALL=C sed -E "s/^($before_comment)?#.*/\\1/" "$profile" |
    LC_ALL=C grep -aqE "(^|[^A-Za-z0-9_])$env_var="
}

append_profile_export() {
  local env_var="$1"
  local value="$2"
  local profile="$3"
  local msg="$4"

  # Do not join the export to a last line that has no newline
  if [[ $DRY_RUN -eq 0 && -s "$profile" && $(tail -c1 "$profile" | wc -l) -eq 0 ]]; then
    append_line "" "$profile"
  fi
  append_line "$(format_profile_export "$env_var" "$value")" "$profile" "$msg"
}

print_profile_export() {
  local env_var="$1"
  local value="$2"

  format_profile_export "$env_var" "$value"
  printf "\n"
}

print_source_command() {
  local profile="$1"
  local quoted_profile

  quoted_profile=$(shell_quote "$profile")
  printf "source %s\n" "$quoted_profile"
}

# Function to execute or echo command based on DRY_RUN
execute_cmd() {
  local msg="$1"
  shift

  if [[ $DRY_RUN -eq 1 ]]; then
    printf "[DRY RUN] Would execute:"
    printf " %q" "$@"
    printf "\n"
    [[ -n "$msg" ]] && echo "[DRY RUN] $msg"
  else
    if ! "$@"; then
      echo "Error: Command failed: $*"
      exit 1
    fi
    [[ -n "$msg" ]] && echo "$msg"
  fi
}

# Print the certifi bundle of the newest Azure CLI in the first location that
# has one. Leftovers of an old installation, without a usable bundle, are passed over.
find_certifi_bundle() {
  local brew_path bundle

  for brew_path in "$@"; do
    [ -d "$brew_path" ] || continue
    while IFS= read -r bundle; do
      if [ -s "$bundle" ] && [ -r "$bundle" ]; then
        printf "%s\n" "$bundle"
        return
      fi
    done < <(find -H "$brew_path" -path "*/libexec/lib/python*/site-packages/certifi/cacert.pem" 2>/dev/null | sort -rV)
  done
}

if [[ $INSTALL_AZURE -eq 1 ]]; then
  # Homebrew locations for Azure CLI, current ones first
  # (Caskroom: the cask; Cellar: the former formula that it replaced)
  HOMEBREW_PATHS=(
    "/opt/homebrew/Caskroom/azure-cli"
    "/usr/local/Caskroom/azure-cli"
    "/opt/homebrew/Cellar/azure-cli"
    "/usr/local/Cellar/azure-cli"
  )

  CERTIFI_PATH=$(find_certifi_bundle "${HOMEBREW_PATHS[@]}")
  if [ -z "$CERTIFI_PATH" ]; then
    echo "Could not find Azure CLI Python installation with a certificate bundle in any known Homebrew location:"
    printf "  %s\n" "${HOMEBREW_PATHS[@]}"
    exit 1
  fi
  echo "Found Azure CLI Python at: ${CERTIFI_PATH%/site-packages/certifi/cacert.pem}"

  # Create the Azure bundle
  execute_cmd "Copied original certificate bundle to: $AZURE_BUNDLE" cp "$CERTIFI_PATH" "$AZURE_BUNDLE"

  # Append Zscaler certificate
  append_line "" "$AZURE_BUNDLE" # Add newline for cleaner separation
  append_file "$ZSCALER_CERT" "$AZURE_BUNDLE" "Zscaler certificate appended to bundle"

  echo
  echo "Certificate bundle created at: $AZURE_BUNDLE"
  echo
fi

if [[ $UPDATE_PROFILE -eq 1 ]]; then
  PROFILE=$(detect_profile)
  if [[ -n "$PROFILE" ]]; then
    # Add environment variables
    for env_var in "${ENV_NAMES[@]}"; do
      if profile_sets "$env_var" "$PROFILE"; then
        echo "Environment variable $env_var already exists in $PROFILE"
      else
        append_profile_export "$env_var" "$ZSCALER_BUNDLE" "$PROFILE" "Added environment variable $env_var to $PROFILE"
      fi
    done

    # Handle REQUESTS_CA_BUNDLE specially for Azure CLI
    if [[ $INSTALL_AZURE -eq 1 ]]; then
      if profile_sets "REQUESTS_CA_BUNDLE" "$PROFILE"; then
        echo "Environment variable REQUESTS_CA_BUNDLE already exists in $PROFILE"
      else
        append_profile_export "REQUESTS_CA_BUNDLE" "$AZURE_BUNDLE" "$PROFILE" "Added environment variable REQUESTS_CA_BUNDLE for Azure CLI to $PROFILE"
      fi
    fi

    if [[ $DRY_RUN -eq 0 ]]; then
      echo "To apply changes immediately, run:"
      print_source_command "$PROFILE"
    fi
  else
    echo "Could not detect shell profile. Please manually add these environment variables:"
    for env_var in "${ENV_NAMES[@]}"; do
      print_profile_export "$env_var" "$ZSCALER_BUNDLE"
    done
    if [[ $INSTALL_AZURE -eq 1 ]]; then
      print_profile_export "REQUESTS_CA_BUNDLE" "$AZURE_BUNDLE"
    fi
  fi
fi
