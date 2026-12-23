# Show neofetch only in interactive TTYs outside VS Code
# (kept above p10k instant prompt to avoid initialization warnings)
if [[ -o interactive && -t 1 && "${TERM_PROGRAM:-}" != "vscode" ]] && command -v neofetch >/dev/null 2>&1; then
  neofetch
fi

# Enable Powerlevel10k instant prompt. Should stay close to the top of ~/.zshrc.
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

setopt histignorealldups sharehistory

# Keep 1000 lines of history within the shell and save it to ~/.zsh_history
HISTSIZE=1000
SAVEHIST=1000
HISTFILE=~/.zsh_history

# Use modern completion system (refresh security audit at most once per day)
autoload -Uz compinit
if [[ ! -f "${ZDOTDIR:-$HOME}/.zcompdump" || -n "${ZDOTDIR:-$HOME}"/.zcompdump(N.mh+24) ]]; then
  compinit
else
  compinit -C
fi

zstyle ':completion:*' auto-description 'specify: %d'
zstyle ':completion:*' completer _expand _complete _correct _approximate
zstyle ':completion:*' format 'Completing %d'
zstyle ':completion:*' group-name ''
zstyle ':completion:*' menu select=2
if command -v dircolors >/dev/null 2>&1; then
  eval "$(dircolors -b)"
  zstyle ':completion:*:default' list-colors ${(s.:.)LS_COLORS}
fi
zstyle ':completion:*' list-colors ''
zstyle ':completion:*' list-prompt %SAt %p: Hit TAB for more, or the character to insert%s
zstyle ':completion:*' matcher-list '' 'm:{a-z}={A-Z}' 'm:{a-zA-Z}={A-Za-z}' 'r:|[._-]=* r:|=* l:|=*'
zstyle ':completion:*' menu select=long
zstyle ':completion:*' select-prompt %SScrolling active: current selection at %p%s
zstyle ':completion:*' use-compctl false
zstyle ':completion:*' verbose true

zstyle ':completion:*:*:kill:*:processes' list-colors '=(#b) #([0-9]#)*=0=01;31'
zstyle ':completion:*:kill:*' command 'ps -u $USER -o pid,%cpu,tty,cputime,cmd'

# Load Powerlevel10k
if [[ -f /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme ]]; then
  # If it was installed through the package manager, source it
  # (e.g., in Arch Linux, the package 'zsh-theme-powerlevel10k')
  source /usr/share/zsh-theme-powerlevel10k/powerlevel10k.zsh-theme
elif [[ -f ~/.zplug/repos/romkatv/powerlevel10k/powerlevel10k.zsh-theme ]]; then
  # If it was installed through zplug, source it
  source ~/.zplug/repos/romkatv/powerlevel10k/powerlevel10k.zsh-theme
elif [[ -f ~/powerlevel10k/powerlevel10k.zsh-theme ]]; then
  # In any other case, assume that it is located in the home folder
  source ~/powerlevel10k/powerlevel10k.zsh-theme
fi

# Load aliases and shortcuts if existent
[[ ! -f "$HOME/zsh/aliasrc" ]] || source "$HOME/zsh/aliasrc"

# Load zsh-autosuggestions and zsh-syntax-highlighting
if [[ -d /usr/share/zsh/plugins ]]; then
  # Arch-based locations
  [[ -f /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh ]] && source /usr/share/zsh/plugins/zsh-autosuggestions/zsh-autosuggestions.zsh
  [[ -f /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] && source /usr/share/zsh/plugins/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
else
  # Ubuntu-based locations
  [[ -f /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]] && source /usr/share/zsh-autosuggestions/zsh-autosuggestions.zsh
  [[ -f /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]] && source /usr/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
fi

# Custom ZSH keybinds (Ctrl+Space for autosuggest)
(( $+widgets[autosuggest-accept] )) && bindkey '^ ' autosuggest-accept

# Load zoxide if installed, else load autojump
if command -v zoxide >/dev/null 2>&1; then
  eval "$(zoxide init zsh)"
elif [[ -f /usr/share/autojump/autojump.zsh ]]; then
  source /usr/share/autojump/autojump.zsh
fi

# To customize prompt, run `p10k configure` or edit ~/.p10k.zsh
[[ ! -f ~/.p10k.zsh ]] || source ~/.p10k.zsh

# Load zsh-nvm only in interactive shells when nvm is actually installed
# (keeps Nix Node untouched and avoids startup overhead otherwise)
if [[ -o interactive && -n "${NVM_DIR:-}" && -s "$NVM_DIR/nvm.sh" && -f "$HOME/.zsh-nvm/zsh-nvm.plugin.zsh" ]]; then
  # Optional: export NVM_LAZY_LOAD=true here if you install nvm later
  source "$HOME/.zsh-nvm/zsh-nvm.plugin.zsh"
fi

# home/end/del keybinds
# urxvt
bindkey "^[[7~" beginning-of-line
bindkey "^[[8~" end-of-line
bindkey "^[[3~" delete-char
# alacritty
bindkey "^[[H" beginning-of-line
bindkey "^[[F" end-of-line
