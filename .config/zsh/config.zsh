eval "$(direnv hook zsh)"

source ~/.nix-profile/share/zsh-autosuggestions/zsh-autosuggestions.zsh
source <(fzf --zsh)

autoload -Uz vcs_info add-zsh-hook
add-zsh-hook precmd vcs_info
zstyle ':vcs_info:git:*' formats '%b '
setopt PROMPT_SUBST
PROMPT='%F{green}%n %F{cyan}%~%f %F{red}${vcs_info_msg_0_}%f$ '

# Per-machine git settings that depend on the username. Static settings live
# in ~/.config/git/config.
export GIT_CONFIG_COUNT=1
export GIT_CONFIG_KEY_0=spice.branchCreate.prefix
export GIT_CONFIG_VALUE_0="$USER/"

alias config='/usr/bin/git --git-dir=$HOME/.mycfg/ --work-tree=$HOME'

alias ll='ls -alF --color=auto'
alias rebase='gsw main && git pull && gs rr'

alias gaa='git add -A'
alias grm='git rebase -i main'
alias grc='git rebase --continue'
alias gsw='git switch'
alias gst='git status'

alias gcc=create_commit
alias gcm='git commit -m'
alias gcf='gs cc -a -m'
alias gca='gs ca -a --no-edit'

alias gbd=clean_git_branches
alias gbc='gsw $(git branch --sort=-committerdate --format="%(refname:short) - %(contents:subject)" | fzf --height 40% --reverse | awk "{print \$1}")'
alias gbl='gs ll -a'

alias resync='gs rs && gs rr'

# Usage: bupdate [profile]
# Installs the shared Brewfile, plus ~/.config/Brewfile.<profile> if given.
function bupdate() {
    if [ $# -gt 1 ]; then
        echo "usage: bupdate [profile]  (e.g. personal, work)"
        return 1
    fi

    local profile_file=""
    if [ $# -eq 1 ]; then
        profile_file="$HOME/.config/Brewfile.$1"
        if [ ! -f "$profile_file" ]; then
            echo "ERROR: $profile_file does not exist."
            return 1
        fi
    fi

    brew update &&
        brew bundle install --file="$HOME/.config/Brewfile" || return 1

    if [ -n "$profile_file" ]; then
        brew bundle install --file="$profile_file" || return 1
    fi

    brew upgrade
}

function create_commit() {
    if [ $# -eq 0 ]; then
        echo "No arguments provided. Exiting."
        return 1
    fi

    parent="$(git rev-parse --abbrev-ref HEAD)"
    gs bc -a -m $1
    git branch --set-upstream-to=$parent
}

function clean_git_branches() {
    git branch --merged | grep -vE "(^\\*|main|master)" | xargs git branch -d
}

function rtmux() {
    kitten ssh -t $1 "if tmux -qu has; then tmux -qu attach; else EDITOR=hx tmux -qu new; fi"
}

function clipcopy() {
    printf '\033]52;c;%s\a' "$(cat | base64 | tr -d '\n')"
}
