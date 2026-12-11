#!/bin/bash

#   __|    \    _ \  |      _ \   __| __ __| __ __|
#  (      _ \     /  |     (   | (_ |    |      |
# \___| _/  _\ _|_\ ____| \___/ \___|   _|     _|

# scripts/icarus.sh
# Created 1/18/25 - 6:35 PM UK Time (London) by carlogtt

# Script Options
set -o errexit  # Exit immediately if a command exits with a non-zero status
set -o pipefail # Exit status of a pipeline is the status of the last cmd to exit with non-zero

declare -r red=$'\033[31m'
declare -r bg_red=$'\033[41m'
declare -r bold_black=$'\033[1;30m'
declare -r end=$'\033[0m'

# Script Paths
script_dir_abs="$(realpath -- "$(dirname -- "${BASH_SOURCE[0]}")")"
declare -r script_dir_abs
project_root_dir_abs="$(realpath -- "${script_dir_abs}/..")"
declare -r project_root_dir_abs

python_interpreter_abs="${project_root_dir_abs}/runtime/env/bin/python3"
declare -r python_interpreter_abs
log_path="${project_root_dir_abs}/log"
declare -r log_path
log_filepath="${project_root_dir_abs}/log/icarus.log"
declare -r log_filepath

# Setting up the environment variables.
# Managed (production) installs: the only checkouts that `icarus --update`
# may reset or that may install their own runtime. Any other checkout is a
# development one, wherever it is cloned. Add new prod locations here.
prod_install_dirs=("${HOME}/.icarus")

# What is the repo's root? the repo we are currently in.
cwd_repo_root="$(git rev-parse --show-toplevel 2>/dev/null)" || cwd_repo_root=""

# Is the given (absolute, resolved) directory one of the prod installs?
function is_prod_install() {
    local prod_dir prod_dir_abs
    for prod_dir in "${prod_install_dirs[@]}"; do
        prod_dir_abs="$(realpath -- "${prod_dir}" 2>/dev/null)" || continue
        if [[ -n "${prod_dir_abs}" && "${1}" == "${prod_dir_abs}" ]]; then
            return 0
        fi
    done
    return 1
}

# Is the running icarus the development environment icarus?
if is_prod_install "${project_root_dir_abs}"; then
    IS_ICARUS_DEV=false
else
    IS_ICARUS_DEV=true
fi
# Are we in the icarus development environment? i.e. inside an icarus
# repo (one that has scripts/icarus.sh) that is not a prod install.
if [[ -f "${cwd_repo_root}/scripts/icarus.sh" ]] && ! is_prod_install "${cwd_repo_root}"; then
    ICARUS_ENV="dev"
else
    ICARUS_ENV="prod"
fi
declare -r -x ICARUS_ENV
declare -r -x IS_ICARUS_DEV

# Validate we are not running the prod script on the dev env.
if [[ "${ICARUS_ENV}" == "dev" && "${IS_ICARUS_DEV}" == false ]]; then
    echo "${bg_red}${bold_black}[ERROR]${end} - You cant run production icarus in the development environment"
    exit 1
fi

# Check if the --update option is called.
if [[ "$1" == '--update' ]]; then
    if [[ "${IS_ICARUS_DEV}" == true ]]; then
        echo -e "${bg_red}${bold_black}[WARNING]${end}"
        echo -e " You are about to run ${red}git reset --hard${end} in the development environment!"
        echo -e " Operation Interrupted! Only available in PROD!"
        echo -e " Use make build-runtime in dev!"
        exit 1
    fi
    echo -e "Updating icarus CLI please wait..."
    mkdir -p "${log_path}"
    {
        echo -e "[$(date '+%Y-%m-%d %T %Z')] Running icarus --update"
        pushd "${project_root_dir_abs}"
        git fetch --all --prune
        git reset --hard origin/HEAD
        git pull --rebase=false
        bash "${project_root_dir_abs}/scripts/build_runtime.sh"
    } >"${log_filepath}" 2>&1 || {
        echo -e "${bg_red}${bold_black}[ERROR]${end} - Failed to install icarus CLI"
        echo -e " logs saved in ${log_filepath}"
        exit 1
    }
    echo -e "icarus CLI updated!"
    echo -e ""
fi

# Ensure the virtual environment exists.
if [ ! -x "${python_interpreter_abs}" ]; then
    if [[ "${IS_ICARUS_DEV}" == true ]]; then
        echo -e "${bg_red}${bold_black}[WARNING]${end}"
        echo -e " Operation Interrupted! Only available in PROD!"
        echo -e " Use make build-runtime in dev!"
        exit 1
    fi
    echo -e "Installing icarus CLI please wait..."
    mkdir -p "${log_path}"
    {
        echo -e "[$(date '+%Y-%m-%d %T %Z')] ${python_interpreter_abs} not found! rebuilding env"
        pushd "${project_root_dir_abs}"
        bash "${project_root_dir_abs}/scripts/build_runtime.sh"
    } >"${log_filepath}" 2>&1 || {
        echo -e "${bg_red}${bold_black}[ERROR]${end} - Failed to install icarus CLI"
        echo -e " logs saved in ${log_filepath}"
        exit 1
    }
    echo -e "icarus CLI installed!"
    echo -e ""
fi

# Execute the main CLI script with the virtual environment's Python.
exec "${python_interpreter_abs}" -m icarus "$@"
