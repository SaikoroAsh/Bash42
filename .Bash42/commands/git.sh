### Git ###

unalias gg 2>/dev/null
gg()
{
        if [[ $# == 0 ]]; then
                echo -e '\033[31mPlease specify a file extension like "c" "py"...\033[0m'
                return 1
        fi
        git rev-parse --is-inside-work-tree &>/dev/null || { echo "not a git repo"; return 1; }
        local arg
        local -a specs=()
        for arg in "$@"
        do
                # Git pathspec: matches at any depth and also stages deleted files
                specs+=("*.$arg")
                git add -- "*.$arg"
        done
        # Without this check, a wrong extension would commit whatever was already staged
        if git diff --cached --quiet -- "${specs[@]}"; then
                echo -e "\033[31mNothing to commit for: $*\033[0m"
                return 1
        fi
        git commit
}


alias ga="git add"


alias gaa="git add --all"


alias gu="git add -u"


alias gs="git status"


# Push the current branch, and set its upstream on origin if it has none yet (new branch).
# With arguments, it is a plain git push.
_b42_push()
{
	if (( $# )) || git rev-parse --abbrev-ref '@{u}' &>/dev/null; then
		git push "$@"
	else
		git push -u origin HEAD
	fi
}


alias gp="_b42_push"


alias gl="git pull"


alias gc="git clone"


alias gav="git branch -av"


alias gbc="git checkout -b"


alias grpo="git remote prune origin"

alias grv="git remote -v"

gcd()
{
	    if [[ $# == 1 ]]; then
                git clone $1 && cd $(basename "$_" .git)
        elif [[ $# == 2 ]]; then
                git clone $1 $2 && cd $2
        elif [[ $# == 0 ]]; then
                echo -e '\033[31mPlease specify a git repository.\033[0m'
        fi
}


gd()
{
	if [[ -z $1 ]]; then
		echo -e '\033[31mPlease specify a commit message.\033[0m'
		return 1
	fi
	# "$*" so that the message also works without quotes
	git commit -m "$*" && _b42_push
}


gre()
{
	if [[ -z $1 ]]; then
		echo -e '\033[31mPlease specify the new remote URL.\033[0m'
		return 1
	fi
	git rev-parse --is-inside-work-tree &>/dev/null || { echo "not a git repo"; return 1; }
	# Check the new remote before touching the current one, so a typo never leaves the repo without origin
	git ls-remote "$1" &>/dev/null || { echo -e "\033[31mError: cannot reach $1\033[0m"; return 1; }
	if git remote get-url origin &>/dev/null; then
		git remote set-url origin "$1" && echo "Remote updated" || { echo "Error: Update remote"; return 1; }
	else
		git remote add origin "$1" && echo "New remote added" || { echo "Error: Add remote"; return 1; }
	fi
	git push --set-upstream origin "$(git branch --show-current)" && echo "Push done" || echo "Error: Push"
}

gbr() {
    # Internal helpers are removed once gbr returns
    trap 'unset -f _gbr_load _gbr_checkout _gbr_reload _gbr_rebuild_display _gbr_emit; trap - RETURN' RETURN
    git rev-parse --is-inside-work-tree &>/dev/null || { echo "gbr: not a git repository" >&2; return 1; }

    local -a branches
    # Branches that only exist on a remote: name -> remote/name
    local -A remote_of

    # Local branches first, then the remote ones without a local copy: each name is listed once
    _gbr_load() {
        local name sym remote
        local -A known=()
        remote_of=()
        mapfile -t branches < <(git for-each-ref --format='%(refname:lstrip=2)' refs/heads/ 2>/dev/null)
        for name in "${branches[@]}"; do known["$name"]=1; done
        # origin goes first, so it wins when several remotes have the same branch
        while IFS= read -r remote; do
            while IFS=$'\t' read -r name sym; do
                name=${name#"refs/remotes/$remote/"}
                # origin/HEAD is only an alias of another branch
                [[ -n $sym || -n ${known["$name"]} ]] && continue
                known["$name"]=1
                branches+=("$name")
                remote_of["$name"]="$remote/$name"
            done < <(git for-each-ref --format='%(refname)%09%(symref)' "refs/remotes/$remote/" 2>/dev/null)
        done < <(git remote | grep -x origin; git remote | grep -vx origin)
    }

    # A remote-only branch gets a local copy that tracks it
    _gbr_checkout() {
        if [[ -n ${remote_of["$1"]} ]]; then
            git checkout -b "$1" --track "refs/remotes/${remote_of["$1"]}"
        else
            git checkout "$1"
        fi
    }

    # Refresh the list and put the cursor back on the current branch
    _gbr_reload() {
        local i
        _gbr_load
        current=$(git branch --show-current)
        _gbr_rebuild_display
        count_display=${#display_label[@]}
        cur=0
        for i in "${!display_branch[@]}"; do [[ "${display_branch[$i]}" == "$current" ]] && cur=$i; done
    }

    _gbr_load
    local n=${#branches[@]}
    (( n == 0 )) && { echo "gbr: no branches yet (no commits)" >&2; return 1; }

    local current=$(git branch --show-current)
    local merge_src=""
    local merge_note=""
    local note=""

    _gbr_rebuild_display() {
        declare -A parent_of child_map seen
        for br in "${branches[@]}"; do
            parent_of["$br"]=""
            child_map["$br"]=""
            seen["$br"]=0
        done

        for br in "${branches[@]}"; do
            local best=""
            for other in "${branches[@]}"; do
                [[ "$other" == "$br" ]] && continue
                if [[ "$br" == "$other"/* ]]; then
                    if [[ -z "$best" || ${#other} -gt ${#best} ]]; then
                        best="$other"
                    fi
                fi
            done
            if [[ -n "$best" ]]; then
                parent_of["$br"]="$best"
                child_map["$best"]+="$br"$'\n'
            fi
        done

        display_label=()
        display_branch=()
        _gbr_emit() {
            local node="$1" depth="$2"
            [[ "${seen[$node]}" == "1" ]] && return
            seen["$node"]=1
            local idx=${#display_label[@]}
            # Only drop the prefix already shown by the parent, so fix/a and feat/a stay distinct
            local short="$node"
            [[ -n "${parent_of[$node]}" ]] && short="${node#"${parent_of[$node]}"/}"
            display_label[idx]="$(printf '%*s' $((depth * 2)) '')$short"
            display_branch[idx]="$node"
            local -a kids=()
            if [[ -n "${child_map[$node]}" ]]; then
                IFS=$'\n' read -r -d '' -a kids < <(printf '%s\0' "${child_map[$node]}")
            fi
            for child in "${kids[@]}"; do
                [[ -z "$child" ]] && continue
                _gbr_emit "$child" $((depth + 1))
            done
        }

        for br in "${branches[@]}"; do
            if [[ -z "${parent_of[$br]}" ]]; then
                _gbr_emit "$br" 0
            fi
        done

        for br in "${branches[@]}"; do
            [[ "${seen[$br]}" == "1" ]] && continue
            _gbr_emit "$br" 0
        done
    }

    _gbr_rebuild_display
    local cur=0 top=0
    local count_display=${#display_label[@]}
    for i in "${!display_branch[@]}"; do [[ "${display_branch[$i]}" == "$current" ]] && cur=$i; done

    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' REV=$'\e[7m'
    local RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m' CYN=$'\e[36m'
    local BG=$'\e[48;5;237m'

    local old; old=$(stty -g); stty -echo -isig
    tput smcup; tput civis

    while true; do
        local cols rows vis end
        cols=$(tput cols); rows=$(tput lines)
        vis=$(( rows - 6 )); (( vis < 3 )) && vis=3
        (( cur < top )) && top=$cur
        (( cur >= top + vis )) && top=$(( cur - vis + 1 ))

        printf '\e[H\e[J'
        printf -v rule '%*s' $(( cols - 2 )) ''; rule=${rule// /─}
        pill=$'\e[30;46m BRANCHES \e[0m'
        printf ' %s%sgbr%s  %s⎇%s %s%s%s   %s   %s%d/%d%s\n' \
            "$B" "$CYN" "$R" "$D" "$R" "$B" "$current" "$R" "$pill" "$D" "$((cur+1))" "$count_display" "$R"
        printf ' %s%s%s\n' "$D" "$rule" "$R"

        end=$(( top + vis )); (( end > count_display )) && end=$count_display
        for (( i = top; i < end; i++ )); do
            local bg ptr box lbl branchname
            bg=""; ptr=" "
            if [[ $i -eq $cur ]]; then bg=$BG; ptr="${CYN}▌"; fi
            branchname="${display_branch[$i]}"
            if [[ -n $branchname ]]; then
                if [[ "$branchname" == "$merge_src" ]]; then
                    box="${YEL}●"
                elif [[ "$branchname" == "$current" ]]; then
                    box="${GRN}●"
                else
                    box="${D}○"
                fi
            else
                box="${D}○"
            fi
            lbl="${display_label[$i]}"
            line="${bg} ${ptr}${R}${bg} ${box}${R}${bg}  ${B}${lbl}${R}${bg}"
            [[ -n $branchname && -n ${remote_of["$branchname"]} ]] && line+=" ${D}(remote)${R}${bg}"
            printf '%s\e[K%s\n' "$line" "$R"
        done
        for (( i = end - top; i < vis; i++ )); do echo; done

        if [[ -n $merge_note ]]; then printf ' %s⚠ %s%s\n' "$YEL" "$merge_note" "$R"; else echo; fi
        if [[ -n $note ]]; then printf ' %s⚠ %s%s\n' "$YEL" "$note" "$R"; else echo; fi
        printf ' %s↑↓%s move  %senter%s checkout  %sM%s merge  %sR%s delete  %sq%s quit%s\n' "$B" "$R" "$B" "$R" "$B" "$R" "$B" "$R" "$B" "$R"

        IFS= read -rsn1 k
        note=""
        merge_note=""
        if [[ $k == $'\e' ]]; then
            read -rsn2 -t 0.05 k || true
            case $k in
                "[A") (( cur > 0 )) && (( cur-- )) ;;
                "[B") (( cur < count_display - 1 )) && (( cur++ )) ;;
            esac
        elif [[ $k == "" ]]; then
            break
        elif [[ $k == q || $k == $'\x03' ]]; then
            cur=-1; break
        elif [[ $k == m || $k == M ]]; then
            local selected="${display_branch[$cur]}"
            if [[ -z "$selected" ]]; then
                merge_note="no branch selected"
                continue
            fi
            if [[ -z "$merge_src" ]]; then
                merge_src="$selected"
                merge_note="merge source: $selected"
                continue
            fi
            if [[ "$selected" == "$merge_src" ]]; then
                merge_src=""
                merge_note="merge cancelled"
                continue
            fi

            local target="$selected"
            local source="$merge_src"
            local source_ref="refs/heads/$source"
            [[ -n ${remote_of["$source"]} ]] && source_ref="refs/remotes/${remote_of["$source"]}"
            tput cup $(( rows - 1 )) 0; tput el
            printf ' \e[30;46m MERGE \e[0m Merge %s into %s? %s(y/n)%s ' "$source" "$target" "$B" "$R"
            IFS= read -rsn1 k
            if [[ $k == [yYoO] ]]; then
                if _gbr_checkout "$target" >/dev/null 2>&1; then
                    _gbr_reload
                    if git rev-parse --abbrev-ref --symbolic-full-name '@{u}' >/dev/null 2>&1; then
                        git pull --ff-only >/dev/null 2>&1 || {
                            merge_src=""
                            merge_note="pull failed for $target"
                            continue
                        }
                    else
                        git fetch --all --prune >/dev/null 2>&1 || true
                        if git ls-remote --exit-code --heads origin "$target" >/dev/null 2>&1; then
                            git pull --ff-only origin "$target" >/dev/null 2>&1 || {
                                merge_src=""
                                merge_note="pull failed for $target"
                                continue
                            }
                        fi
                    fi
                    if git merge --no-edit "$source_ref" >/dev/null 2>&1; then
                        _gbr_reload
                        merge_src=""
                        merge_note="merged $source into $target"
                        continue
                    else
                        merge_src=""
                        merge_note="merge failed: $source -> $target"
                        continue
                    fi
                else
                    merge_src=""
                    merge_note="checkout failed: $target"
                    continue
                fi
            fi
            merge_src=""
            continue
        elif [[ $k == r || $k == R ]]; then
            local target="${display_branch[$cur]}"
            if [[ -z "$target" ]]; then
                note="no branch selected"
                continue
            fi
            if [[ "$target" == "$current" ]]; then
                note="cannot delete current branch"
                continue
            fi
            if [[ -n ${remote_of["$target"]} ]]; then
                note="$target only exists on the remote: nothing to delete here"
                continue
            fi
            tput cup $(( rows - 1 )) 0; tput el
            printf ' \e[30;41m DELETE \e[0m Delete branch %s? %s(y/n)%s ' "$target" "$B" "$R"
            IFS= read -rsn1 k
            if [[ $k == [yYoO] ]]; then
                # -d refuses to delete unmerged work: only force it after a second, explicit confirmation
                local tip lost deleted=0
                tip=$(git rev-parse --short "refs/heads/$target")
                if git branch -d -- "$target" >/dev/null 2>&1; then
                    deleted=1
                else
                    lost=$(git rev-list --count "refs/heads/$target" --not HEAD)
                    tput cup $(( rows - 1 )) 0; tput el
                    printf ' \e[30;41m UNMERGED \e[0m %s has %s commit(s) not in %s. Delete anyway? %s(y/n)%s ' \
                        "$target" "$lost" "${current:-HEAD}" "$B" "$R"
                    IFS= read -rsn1 k
                    [[ $k == [yYoO] ]] || { note="$target kept"; continue; }
                    git branch -D -- "$target" >/dev/null 2>&1 && deleted=1
                fi
                if (( deleted )); then
                    _gbr_reload
                    note="$target deleted (was $tip)"
                    continue
                else
                    note="could not delete $target"
                fi
            fi
            continue
        fi
    done

    tput cnorm; tput rmcup; stty "$old"
    (( cur < 0 )) && return 0
    sel_branch="${display_branch[$cur]}"
    if [[ -z $sel_branch ]]; then echo "No branch at selection"; return 1; fi
    _gbr_checkout "$sel_branch"
}

gsc() {
    git rev-parse --is-inside-work-tree &>/dev/null || { echo "not a git repo"; return 1; }

    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' REV=$'\e[7m'
    local RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m' CYN=$'\e[36m'
    local BG=$'\e[48;5;237m'

    # git status gives paths from the root of the repo, so every command below runs from there
    local root=$(git rev-parse --show-toplevel)
    local -a gitr=(git -C "$root" --literal-pathspecs)
    local -a paths=() from=() st=() sl=() sc=() checked=() staged=()
    local e x y l p o _
    while IFS= read -r -d '' e; do
        x=${e:0:1}; y=${e:1:1}; p=${e:3}
        # Renames and copies are followed by the old path
        o=""; [[ $x == [RC] || $y == [RC] ]] && IFS= read -r -d '' o
        paths+=("$p"); from+=("$o"); st+=("${e:0:2}")
        l=$x; [[ $l == " " ]] && l=$y
        sl+=("$l")
        case $l in
            M) sc+=("$YEL") ;; A) sc+=("$GRN") ;; D) sc+=("$RED") ;;
            R|C) sc+=("$CYN") ;; *) sc+=("$BLU") ;;
        esac
        if [[ $x != " " && $x != "?" ]]; then staged+=(1); checked+=(1)
        else staged+=(0); checked+=(0); fi
    done < <(git -c core.quotePath=false status --porcelain -z)

    local n=${#paths[@]}
    (( n == 0 )) && { echo "nothing to commit"; return 0; }

    local cur=0 top=0 mode=nav msg="" pos=0 note="" go=0 push=0
    local k rest i c cols rows vis end ch box bg ptr dir base maxw rule fill txt pill v old branch line
    local -a picks=()
    branch=$(git branch --show-current)
    old=$(stty -g); stty -echo -isig
    tput smcup; tput civis

    while true; do
        cols=$(tput cols); rows=$(tput lines)
        vis=$(( rows - 9 )); (( vis < 3 )) && vis=3
        (( cur < top )) && top=$cur
        (( cur >= top + vis )) && top=$(( cur - vis + 1 ))
        c=0; for i in "${checked[@]}"; do (( c += i )); done
        end=$(( top + vis )); (( end > n )) && end=$n
        printf -v rule '%*s' $(( cols - 2 )) ''; rule=${rule// /─}

        printf '\e[H\e[J'
        if [[ $mode == nav ]]; then pill=$'\e[30;46m FILES \e[0m'; else pill=$'\e[30;45m MESSAGE \e[0m'; fi
        printf ' %s%sgsc%s  %s⎇%s %s%s%s   %s   %s%d/%d selected%s\n' \
            "$B" "$CYN" "$R" "$D" "$R" "$B" "$branch" "$R" "$pill" "$D" "$c" "$n" "$R"
        printf ' %s%s%s\n' "$D" "$rule" "$R"

        maxw=$(( cols - 12 ))
        for (( i = top; i < end; i++ )); do
            bg=""; ptr=" "
            if [[ $mode == nav && $i -eq $cur ]]; then bg=$BG; ptr="${CYN}▌"; fi
            if (( checked[i] )); then box="${GRN}●"; else box="${D}○"; fi
            p=${paths[i]}; dir=""; base=$p
            if [[ $p == */* ]]; then dir=${p%/*}/; base=${p##*/}; fi
            if (( ${#dir} + ${#base} > maxw )); then
                v=$(( maxw - ${#base} - 1 )); (( v < 0 )) && v=0
                dir="…${dir: -v}"
            fi
            line="${bg} ${ptr}${R}${bg} ${box}${R}${bg}  ${sc[i]}${B}${sl[i]}${R}${bg}  ${D}${dir}${R}${bg}${base}"
            printf '%s\e[K%s\n' "$line" "$R"
        done
        for (( i = end - top; i < vis; i++ )); do echo; done

        txt=""
        (( top > 0 )) && txt+="↑ $top more  "
        (( end < n )) && txt+="↓ $(( n - end )) more"
        if [[ -n $txt ]]; then
            v=$(( cols - 6 - ${#txt} )); (( v < 0 )) && v=0
            printf -v fill '%*s' "$v" ''; fill=${fill// /─}
            printf ' %s── %s %s%s\n' "$D" "$txt" "$fill" "$R"
        else
            printf ' %s%s%s\n' "$D" "$rule" "$R"
        fi

        if [[ $mode == edit ]]; then
            ch=${msg:pos:1}
            printf ' %s%s✎ Message%s\n' "$B" "$CYN" "$R"
            printf '   %s%s%s%s%s\n' "${msg:0:pos}" "$REV" "${ch:- }" "$R" "${msg:pos+1}"
        else
            printf ' %s✎ Message%s\n' "$D" "$R"
            if [[ -n $msg ]]; then printf '   %s\n' "$msg"
            else printf '   %s(press tab to write)%s\n' "$D" "$R"; fi
        fi
        if [[ -n $note ]]; then printf ' %s⚠ %s%s\n' "$YEL" "$note" "$R"; else echo; fi

        if [[ $mode == nav ]]; then
            printf ' %s↑↓%s%s move%s  %sspace%s%s toggle%s  %sa%s%s all%s  %sd%s%s diff%s  %stab%s%s msg%s  %sc%s%s commit%s  %senter%s%s push%s  %sq%s%s quit%s' \
                "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" \
                "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R"
        else
            printf ' %s←→%s%s cursor%s  %stab%s%s files%s  %senter%s%s push%s  %sesc%s%s files%s' \
                "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R"
        fi

        IFS= read -rsn1 k
        note=""
        if [[ $k == $'\e' ]]; then
            rest=""; IFS= read -rsn2 -t 0.05 rest
            case $rest in
                "[3")        IFS= read -rsn1 -t 0.05 _; k=DEL ;;
                "[1"|"[7")   IFS= read -rsn1 -t 0.05 _; k=HOME ;;
                "[4"|"[8")   IFS= read -rsn1 -t 0.05 _; k=END ;;
                "[A") k=UP ;; "[B") k=DOWN ;; "[C") k=RIGHT ;; "[D") k=LEFT ;;
                "[H") k=HOME ;; "[F") k=END ;;
                "") k=ESC ;;
                *) k=IGN ;;
            esac
        fi

        case $k in
            $'\x03') break ;;
            $'\t')
                if [[ $mode == nav ]]; then mode=edit; pos=${#msg}; else mode=nav; fi
                continue ;;
            ""|c)
                # In the message, "c" is just a letter
                if [[ $k == c && $mode == edit ]]; then :; else
                if (( c == 0 )); then note="no file checked"; continue; fi
                if [[ -z $msg ]]; then note="empty commit message"; mode=edit; pos=${#msg}; continue; fi
                tput cup $(( rows - 1 )) 0; tput el
                if [[ $k == c ]]; then
                    printf ' \e[30;42m COMMIT \e[0m Commit %d file(s) without pushing? %s(y/n)%s ' "$c" "$B" "$R"
                    IFS= read -rsn1 k
                    [[ $k == [yYoO] ]] && { go=1; break; }
                else
                    printf ' \e[30;43m PUSH \e[0m Commit %d file(s) and push? %s(y/n, c = commit only)%s ' "$c" "$B" "$R"
                    IFS= read -rsn1 k
                    [[ $k == [yYoO] ]] && { go=1; push=1; break; }
                    [[ $k == [cC] ]] && { go=1; break; }
                fi
                continue
                fi ;;
        esac

        if [[ $mode == nav ]]; then
            case $k in
                UP|k)   (( cur > 0 )) && (( cur-- )) ;;
                DOWN|j) (( cur < n - 1 )) && (( cur++ )) ;;
                " ")    checked[cur]=$(( 1 - checked[cur] )) ;;
                a)      v=1; (( c == n )) && v=0
                        for (( i = 0; i < n; i++ )); do checked[i]=$v; done ;;
                d)      if [[ ${st[cur]} == "??" ]]; then less -R -- "$root/${paths[cur]}"
                        else "${gitr[@]}" diff HEAD --color=always -- "${paths[cur]}" | less -R; fi
                        tput civis ;;
                q|ESC)  break ;;
            esac
        else
            case $k in
                ESC)   mode=nav ;;
                LEFT)  (( pos > 0 )) && (( pos-- )) ;;
                RIGHT) (( pos < ${#msg} )) && (( pos++ )) ;;
                HOME)  pos=0 ;;
                END)   pos=${#msg} ;;
                DEL)   msg=${msg:0:pos}${msg:pos+1} ;;
                $'\x7f'|$'\b') (( pos > 0 )) && { msg=${msg:0:pos-1}${msg:pos}; (( pos-- )); } ;;
                UP|DOWN|IGN) ;;
                *) if (( ${#k} == 1 )) && [[ $k != [[:cntrl:]] ]]; then
                       msg=${msg:0:pos}$k${msg:pos}; (( pos++ ))
                   fi ;;
            esac
        fi
    done

    tput cnorm; tput rmcup; stty "$old"
    (( go )) || return 0

    for (( i = 0; i < n; i++ )); do
        (( !checked[i] && staged[i] )) || continue
        picks=("${paths[i]}")
        # A staged rename is also the deletion of the old path: unstage both or half of it is committed
        [[ ${st[i]:0:1} == R ]] && picks+=("${from[i]}")
        "${gitr[@]}" reset -q -- "${picks[@]}" || return 1
    done
    for (( i = 0; i < n; i++ )); do
        # Nothing to add when the file is already fully staged (second status column empty)
        (( checked[i] )) && [[ ${st[i]:1:1} != " " ]] || continue
        picks=("${paths[i]}")
        [[ ${st[i]:1:1} == R ]] && picks+=("${from[i]}")
        "${gitr[@]}" add -- "${picks[@]}" || return 1
    done
    git commit -m "$msg" || return 1
    if (( push )); then _b42_push
    else echo -e "${GRN}Committed, not pushed.${R} ${D}Push it with${R} ${B}gp${R}"; fi
}

grc() {
    git rev-parse --is-inside-work-tree &>/dev/null || { echo "not a git repo"; return 1; }
    # Internal helpers are removed once grc returns
    trap 'unset -f _grc_load _grc_more _grc_reword; trap - RETURN' RETURN

    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m'
    local RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' CYN=$'\e[36m'
    local BG=$'\e[48;5;237m'

    # Commits are loaded 300 at a time while scrolling, so huge repos open instantly
    local -a hashes=() dates=() authors=() bodies=()
    local n=0 total=0 loaded_all=0
    _grc_more() {
        (( loaded_all )) && return
        local h a d m count=0
        while IFS=$'\x1f' read -r -d $'\x1e' h a d m; do
            h=${h#$'\n'}
            hashes+=("$h"); authors+=("$a"); dates+=("$d"); bodies+=("$m")
            (( count++ ))
        done < <(git log --skip="$n" -n 300 --format='%h%x1f%an%x1f%ar%x1f%B%x1e' 2>/dev/null)
        n=${#hashes[@]}
        (( count < 300 )) && loaded_all=1
    }
    _grc_load() {
        hashes=(); dates=(); authors=(); bodies=(); n=0; loaded_all=0
        total=$(git rev-list --count HEAD 2>/dev/null || echo 0)
        _grc_more
    }

    # Replace the message of commit number $1 with $2. A message change never changes files,
    # so that commit and every commit after it are rebuilt with their exact same content
    # (git commit-tree) instead of being replayed by a rebase: nothing can conflict, merges and
    # the first commit work too, and the working tree and index are left untouched.
    # On failure, REPLY holds the reason and nothing is changed.
    _grc_reword() {
        local target head c p new msg an ae ad
        local -a parents args
        local -A map=()
        REPLY=""
        target=$(git rev-parse "${hashes[$1]}") && head=$(git rev-parse HEAD) || { REPLY="cannot read the history"; return 1; }
        msg=$(mktemp) || { REPLY="could not create a temporary file"; return 1; }
        for c in "$target" $(git rev-list --reverse --topo-order --ancestry-path "$target..HEAD"); do
            # Parents that were rebuilt are replaced by their new version
            read -r -a parents <<< "$(git rev-list --parents -n 1 "$c")"
            args=()
            for p in "${parents[@]:1}"; do args+=(-p "${map[$p]:-$p}"); done
            if [[ $c == "$target" ]]; then printf '%s\n' "$2" > "$msg"
            else git cat-file commit "$c" | sed '1,/^$/d' > "$msg"; fi
            IFS=$'\x1f' read -r an ae ad < <(git log -1 --format='%an%x1f%ae%x1f%ad' --date=raw "$c")
            new=$(GIT_AUTHOR_NAME=$an GIT_AUTHOR_EMAIL=$ae GIT_AUTHOR_DATE=$ad \
                git commit-tree "$c^{tree}" "${args[@]}" -F "$msg" 2>/dev/null) \
                || { rm -f -- "$msg"; REPLY="could not rebuild commit ${c:0:7}"; return 1; }
            map[$c]=$new
        done
        rm -f -- "$msg"
        # Only moves the branch: HEAD's files are identical, so status, index and working tree stay as they are
        git update-ref -m "grc: edit message of ${hashes[$1]}" HEAD "${map[$head]}" "$head" 2>/dev/null \
            || { REPLY="the branch moved while editing, try again"; return 1; }
    }

    _grc_load
    (( n == 0 )) && { echo "no commits yet"; return 0; }

    local cur=0 top=0 go=0 note="" ok=0 cached=-1 cached_w=0 cached_vis=0 pending="" warn="" full orig tmp editor h1 h2 undo=0
    local -a lines=() refs=()
    local k rest i idx end cols rows vis left_w right_w rule txt fill bg ptr box line old branch pill frame col
    local -a msg_lines=()
    branch=$(git branch --show-current)
    old=$(stty -g); stty -echo -isig
    tput smcup; tput civis
    printf '\e[?7l'

    while true; do
        cols=$(tput cols); rows=$(tput lines)
        vis=$(( rows - 6 )); (( vis < 3 )) && vis=3
        # Load more commits as soon as the view gets close to the end of what is loaded
        while (( !loaded_all && cur + vis >= n )); do _grc_more; done
        (( cur > n - 1 )) && cur=$(( n - 1 ))
        left_w=30
        right_w=$(( cols - left_w - 4 )); (( right_w < 10 )) && right_w=10
        (( cur < top )) && top=$cur
        (( cur >= top + vis )) && top=$(( cur - vis + 1 ))
        end=$(( top + vis )); (( end > n )) && end=$n

        if (( cached != cur || cached_w != right_w || cached_vis != vis )); then
            if [[ -n $pending ]]; then
                msg_lines=("${YEL}${B}new message${R}" ""); txt=$pending
            else
                msg_lines=("${B}${authors[cur]}${R}  ${D}${dates[cur]}${R}" ""); txt=${bodies[cur]}
            fi
            while IFS= read -r line; do msg_lines+=("$line"); done \
                < <(printf '%s\n' "${txt%$'\n'}" | fold -sw "$(( right_w - 1 ))")
            # A message taller than the panel ends with how much is hidden
            if (( ${#msg_lines[@]} > vis )); then
                msg_lines=("${msg_lines[@]:0:vis-1}" "${D}… $(( ${#msg_lines[@]} - vis + 1 )) more lines${R}")
            fi
            cached=$cur; cached_w=$right_w; cached_vis=$vis
        fi

        # The whole frame is built in memory and written in one go to avoid flickering
        frame=$'\e[H'
        if [[ -n $pending ]]; then pill=$'\e[30;45m REWORD \e[0m'; else pill=$'\e[30;41m REVERT \e[0m'; fi
        printf -v line ' %s%sgrc%s  %s⎇%s %s%s%s   %s   %s%d/%d%s\e[K\n' \
            "$B" "$CYN" "$R" "$D" "$R" "$B" "$branch" "$R" "$pill" "$D" "$((cur + 1))" "$total" "$R"
        frame+=$line
        printf -v rule '%*s' $(( cols - 2 )) ''; rule=${rule// /─}
        frame+=" ${D}${rule}${R}"$'\e[K\n'

        for (( i = 0; i < vis; i++ )); do
            idx=$(( top + i ))
            if (( idx < end )); then
                bg=""; ptr=" "
                if (( idx == cur )); then bg=$BG; ptr="${CYN}▌"; fi
                if (( idx == 0 )); then box="${GRN}●"; else box="${D}○"; fi
                printf -v line '%s %s%s%s %s%s%s  %s%s%s%s%*s%s' "$bg" "$ptr" "$R" "$bg" "$box" "$R" "$bg" \
                    "$YEL$B" "${hashes[idx]}" "$R" "$bg" $(( left_w - ${#hashes[idx]} - 6 )) '' "$R"
            else
                printf -v line '%*s' "$left_w" ''
            fi
            frame+="$line ${CYN}│${R} ${msg_lines[i]}"$'\e[K\n'
        done

        txt=""
        (( top > 0 )) && txt+="↑ $top more  "
        (( end < total )) && txt+="↓ $(( total - end )) more"
        txt=${txt%  }
        if [[ -n $txt ]]; then
            fill=$(( cols - 6 - ${#txt} )); (( fill < 0 )) && fill=0
            printf -v line '%*s' "$fill" ''
            frame+=" ${D}── ${txt} ${line// /─}${R}"$'\e[K\n'
        else
            frame+=" ${D}${rule}${R}"$'\e[K\n'
        fi
        # While a new message waits for confirmation, this line lists what the change affects
        if [[ -n $pending && -n $warn ]]; then txt="⚠ $warn"; col="$RED$B"
        elif (( ok )); then txt="✓ $note"; col=$GRN
        elif [[ -n $note ]]; then txt="⚠ $note"; col=$YEL
        else txt=""; fi
        (( ${#txt} > cols - 2 )) && txt="${txt:0:cols-3}…"
        frame+=" ${col}${txt}${R}"$'\e[K\n'
        if [[ -n $pending ]]; then
            printf -v line ' \e[30;45m REWORD \e[0m Save the new message of %s? %s(y/n)%s' "${hashes[cur]}" "$B" "$R"
        else
            printf -v line ' %s↑↓%s%s move%s  %senter%s%s revert to commit%s  %se%s%s edit message%s  %sq%s%s quit%s' \
                "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R"
        fi
        frame+="$line"$'\e[K\e[J'
        printf '%s' "$frame"

        IFS= read -rsn1 k
        note=""; ok=0
        if [[ $k == $'\e' ]]; then
            rest=""; IFS= read -rsn2 -t 0.05 rest
            case $rest in
                "[A") k=UP ;; "[B") k=DOWN ;;
                "[5") IFS= read -rsn1 -t 0.05 _; k=PGUP ;;
                "[6") IFS= read -rsn1 -t 0.05 _; k=PGDN ;;
                "") k=ESC ;;
                *) k=IGN ;;
            esac
        fi

        if [[ -n $pending ]]; then
            if [[ $k == [yYoO] ]]; then
                if _grc_reword "$cur" "$pending"; then
                    _grc_load; ok=1
                    note="message changed"
                    [[ $warn == pushed* ]] && note+=" · push it with: git push --force-with-lease"
                else
                    note="$REPLY, nothing changed"
                fi
            else
                note="edit cancelled"
            fi
            pending=""; cached=-1
            continue
        fi

        case $k in
            UP|k)   (( cur > 0 )) && (( cur-- )) ;;
            DOWN|j) (( cur < n - 1 )) && (( cur++ )) ;;
            PGUP)   (( cur -= vis )); (( cur < 0 )) && cur=0 ;;
            PGDN)   (( cur += vis ))
                    while (( !loaded_all && cur >= n )); do _grc_more; done
                    (( cur > n - 1 )) && cur=$(( n - 1 )) ;;
            q|ESC|$'\x03') break ;;
            e)
                if [[ -d $(git rev-parse --git-path rebase-merge) || -d $(git rev-parse --git-path rebase-apply) ]]; then
                    note="a rebase is already in progress, finish it first"; continue
                fi
                # Edit the whole message in git's editor (core.editor, $VISUAL, $EDITOR or vi).
                # Only these two exact lines are removed afterwards, so "#" lines of the message are kept.
                h1="# ── grc: edit the message of ${hashes[cur]} above, save and quit."
                h2="# ── grc: an empty message cancels. These two lines are removed."
                tmp=$(mktemp) || { note="could not create a temporary file"; continue; }
                printf '%s\n\n%s\n%s\n' "${bodies[cur]%$'\n'}" "$h1" "$h2" > "$tmp"
                editor=$(git var GIT_EDITOR)
                # Leave the alternate screen so the editor gets a normal terminal, then come back
                printf '\e[?7h'; tput rmcup; tput cnorm; stty "$old"
                eval "$editor \"\$tmp\""
                stty -echo -isig; tput smcup; tput civis; printf '\e[?7l'
                mapfile -t lines < "$tmp"; rm -f -- "$tmp"
                full=""
                for line in "${lines[@]}"; do [[ $line == "$h1" || $line == "$h2" ]] || full+="$line"$'\n'; done
                # Trailing blank lines are not part of a message
                full=${full%"${full##*[![:space:]]}"}
                orig=${bodies[cur]}; orig=${orig%"${orig##*[![:space:]]}"}
                if [[ -z $full ]]; then note="edit cancelled (empty message)"; continue; fi
                if [[ $full == "$orig" ]]; then note="message unchanged"; continue; fi
                # Everything else that holds this commit keeps the old version: list it before confirming
                warn=""
                mapfile -t refs < <(git branch -r --contains "${hashes[cur]}" --format='%(refname:lstrip=2)' 2>/dev/null | grep -v '/HEAD$')
                (( ${#refs[@]} )) && warn="pushed (${refs[0]}$( (( ${#refs[@]} > 1 )) && echo " +$(( ${#refs[@]} - 1 ))")): needs force push"
                mapfile -t refs < <(git branch --contains "${hashes[cur]}" --format='%(refname:short)' 2>/dev/null | grep -v '^(' | grep -vxF -- "$branch")
                (( ${#refs[@]} )) && warn+="${warn:+ · }also on branch ${refs[0]}$( (( ${#refs[@]} > 1 )) && echo " +$(( ${#refs[@]} - 1 ))")"
                mapfile -t refs < <(git tag --contains "${hashes[cur]}" 2>/dev/null)
                (( ${#refs[@]} )) && warn+="${warn:+ · }tag ${refs[0]}$( (( ${#refs[@]} > 1 )) && echo " +$(( ${#refs[@]} - 1 ))") stays on old commit"
                # The new message is shown on the right and confirmed on the next key
                pending=$full; cached=-1
                ;;
            "")
                if (( cur == 0 )); then note="already at this commit (HEAD)"; continue; fi
                # With merges, the commits to undo are not simply the ones listed above this one
                undo=$(git rev-list --count "${hashes[cur]}..HEAD")
                if ! git rev-list --first-parent HEAD | grep -q "^${hashes[cur]}"; then
                    tput cup $(( rows - 2 )) 0; tput el
                    printf ' %s⚠ this commit comes from a merged branch: work done outside that branch is undone too%s' "$YEL" "$R"
                fi
                tput cup $(( rows - 1 )) 0; tput el
                printf ' \e[30;41m REVERT \e[0m Revert %d commit(s) back to %s? %s(y/n)%s ' \
                    "$undo" "${hashes[cur]}" "$B" "$R"
                IFS= read -rsn1 k
                [[ $k == [yYoO] ]] && { go=1; break; }
                ;;
        esac
    done

    printf '\e[?7h'
    tput cnorm; tput rmcup; stty "$old"
    (( go )) || return 0

    if ! git diff --quiet || ! git diff --cached --quiet; then
        echo -e "${RED}grc: you have uncommitted changes, commit or stash them first${R}" >&2
        return 1
    fi
    if git rev-parse -q --verify MERGE_HEAD &>/dev/null; then
        echo -e "${RED}grc: a merge is in progress, finish or abort it first${R}" >&2
        return 1
    fi
    local target=${hashes[cur]} subject=${bodies[cur]%%$'\n'*} f
    if git diff --quiet "$target" HEAD; then
        echo "grc: the files are already identical to $target, nothing to revert"
        return 0
    fi
    # Files that come back must not overwrite untracked or ignored files with the same name
    local root=$(git rev-parse --show-toplevel)
    while IFS= read -r -d '' f; do
        if [[ -L $root/$f || ( -e $root/$f && ! -d $root/$f ) ]]; then
            printf '%sgrc: %s exists here but is not tracked, move or remove it first%s\n' "$RED" "$f" "$R" >&2
            return 1
        fi
    done < <(git diff --no-renames --diff-filter=A --name-only -z HEAD "$target")
    # Put the files back exactly as they were at the target, then commit that on top of the history.
    # Nothing is replayed, so there can be no conflict and merge commits are not a problem.
    if ! git read-tree -m -u HEAD "$target"; then
        echo -e "${RED}grc: could not restore the files of $target, nothing changed${R}" >&2
        return 1
    fi
    if git commit -q -m "Revert to $target: $subject"; then
        echo -e "${GRN}Reverted to $target${R} ($undo commit(s) undone)"
    elif git read-tree -m -u "$target" HEAD; then
        echo -e "${RED}grc: the commit failed, your files were put back as they were${R}" >&2
        return 1
    else
        echo -e "${RED}grc: the commit failed, the reverted files are still staged${R}" >&2
        return 1
    fi
}

gcp() {
    git rev-parse --is-inside-work-tree &>/dev/null || { echo "not a git repo"; return 1; }
    git rev-parse -q --verify HEAD &>/dev/null || { echo "no commits yet"; return 1; }

    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m'
    local RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' CYN=$'\e[36m'
    local BG=$'\e[48;5;237m'

    local branch=$(git branch --show-current)
    [[ -z $branch ]] && branch=$(git rev-parse --short HEAD)
    local -a srcs=()
    local s sym
    while IFS=' ' read -r s sym; do
        [[ -n $sym || $s == "$branch" ]] && continue
        srcs+=("$s")
    done < <(git for-each-ref --format='%(refname:short) %(symref)' refs/heads refs/remotes)
    local nb=${#srcs[@]}
    (( nb == 0 )) && { echo "gcp: no other branch to pick from"; return 1; }

    local -a hashes=() dates=() authors=() bodies=() checked=()
    local sb=0 n=0
    _gcp_load() {
        hashes=(); dates=(); authors=(); bodies=(); checked=()
        local h a d m
        while IFS=$'\x1f' read -r -d $'\x1e' h a d m; do
            h=${h#$'\n'}
            hashes+=("$h"); authors+=("$a"); dates+=("$d"); bodies+=("$m"); checked+=(0)
        done < <(git log --right-only --cherry-pick --no-merges \
                    --format='%h%x1f%an%x1f%ar%x1f%B%x1e' "HEAD...${srcs[sb]}" 2>/dev/null)
        n=${#hashes[@]}
    }

    # FILES mode: files that differ between HEAD and the source. The diff goes from here to the
    # source, so A is only on the source (copied) and M is on both sides (replaced). D is ignored.
    local root=$(git rev-parse --show-toplevel)
    local -a gitf=(git -C "$root" --literal-pathspecs) files=() fstat=()
    local wmax=0
    _gcp_load_files() {
        files=(); fstat=(); checked=(); wmax=0
        local e
        while IFS= read -r -d '' e; do
            [[ $e == [AM] ]] || { IFS= read -r -d '' _; continue; }
            fstat+=("$e")
            IFS= read -r -d '' e
            files+=("$e"); checked+=(0)
            (( ${#e} > wmax )) && wmax=${#e}
        done < <(git -c core.quotePath=false diff --no-renames --name-status -z HEAD "${srcs[sb]}")
        n=${#files[@]}
    }
    _gcp_load

    local mode=commits cur=0 top=0 go=0 note="" cached=-1 cached_w=0 cached_vis=0 c
    local k rest i idx end cols rows vis left_w right_w rule txt fill bg ptr box line old pill
    local f p dir base maxw v w sc tot nnew nrep
    local -a msg_lines=() picks=()
    old=$(stty -g); stty -echo -isig
    tput smcup; tput civis
    printf '\e[?7l'

    while true; do
        cols=$(tput cols); rows=$(tput lines)
        vis=$(( rows - 6 )); (( vis < 3 )) && vis=3
        left_w=30
        # File paths get as much room as they need, up to half the screen
        if [[ $mode == files ]]; then
            (( wmax + 10 > left_w )) && left_w=$(( wmax + 10 ))
            (( left_w > cols / 2 )) && left_w=$(( cols / 2 )); (( left_w < 30 )) && left_w=30
        fi
        right_w=$(( cols - left_w - 4 )); (( right_w < 10 )) && right_w=10
        (( cur < top )) && top=$cur
        (( cur >= top + vis )) && top=$(( cur - vis + 1 ))
        end=$(( top + vis )); (( end > n )) && end=$n
        c=0; for i in "${checked[@]}"; do (( c += i )); done
        nnew=0
        if [[ $mode == files ]]; then
            for (( i = 0; i < n; i++ )); do (( checked[i] )) && [[ ${fstat[i]} == A ]] && (( nnew++ )); done
        fi
        nrep=$(( c - nnew ))

        if (( cached != cur || cached_w != right_w || cached_vis != vis )); then
            msg_lines=(); tot=0
            if (( n > 0 )) && [[ $mode == files ]]; then
                f=${files[cur]}
                if [[ $("${gitf[@]}" diff --numstat HEAD "${srcs[sb]}" -- "$f") == -* ]]; then
                    msg_lines=("${D}binary file${R}")
                elif [[ ${fstat[cur]} == A ]]; then
                    tot=$(git cat-file blob "${srcs[sb]}:$f" | awk 'END { print NR }')
                    msg_lines=("${GRN}new file${R}${D} · $tot lines${R}" "")
                    while IFS= read -r line || [[ -n $line ]]; do msg_lines+=("${GRN}+ ${line}${R}"); done \
                        < <(git cat-file blob "${srcs[sb]}:$f" | head -n "$vis")
                    (( tot += 2 ))
                else
                    # The diff header (diff --git, index, ---, +++) is dropped: it starts at the first hunk
                    while IFS= read -r line; do msg_lines+=("$line"); done \
                        < <("${gitf[@]}" diff --color=always HEAD "${srcs[sb]}" -- "$f" | sed -n '/@@/,$p')
                fi
            elif (( n > 0 )); then
                msg_lines=("${B}${authors[cur]}${R}  ${D}${dates[cur]}${R}" "")
                while IFS= read -r line; do msg_lines+=("$line"); done \
                    < <(printf '%s\n' "${bodies[cur]}" | fold -sw "$(( right_w - 1 ))")
            fi
            # Content taller than the panel ends with how much is hidden
            (( tot < ${#msg_lines[@]} )) && tot=${#msg_lines[@]}
            if (( tot > vis )); then
                msg_lines=("${msg_lines[@]:0:vis-1}" "${D}… $(( tot - vis + 1 )) more lines${R}")
            fi
            cached=$cur; cached_w=$right_w; cached_vis=$vis
        fi

        printf '\e[H\e[J'
        if [[ $mode == files ]]; then pill=$'\e[30;46m FILES \e[0m'; else pill=$'\e[30;42m CHERRY-PICK \e[0m'; fi
        printf ' %s%sgcp%s  %s←%s %s%s%s %s→%s  into %s⎇%s %s%s%s   %s   %s%d/%d selected%s\n' \
            "$B" "$CYN" "$R" "$D" "$R" "$B$YEL" "${srcs[sb]}" "$R" "$D" "$R" \
            "$D" "$R" "$B" "$branch" "$R" "$pill" "$D" "$c" "$n" "$R"
        printf -v rule '%*s' $(( cols - 2 )) ''; rule=${rule// /─}
        printf ' %s%s%s\n' "$D" "$rule" "$R"

        for (( i = 0; i < vis; i++ )); do
            idx=$(( top + i ))
            if (( n == 0 && i == 0 )); then
                txt="(nothing new to pick)"; [[ $mode == files ]] && txt="(nothing different)"
                printf '   %s%s%s%*s' "$D" "$txt" "$R" $(( left_w - 3 - ${#txt} )) ''
            elif (( idx < end )); then
                bg=""; ptr=" "
                if (( idx == cur )); then bg=$BG; ptr="${CYN}▌"; fi
                if (( checked[idx] )); then box="${GRN}●"; else box="${D}○"; fi
                if [[ $mode == files ]]; then
                    p=${files[idx]}; dir=""; base=$p
                    if [[ $p == */* ]]; then dir=${p%/*}/; base=${p##*/}; fi
                    # Long paths are cut on the left so the file name stays visible
                    maxw=$(( left_w - 10 ))
                    if (( ${#dir} + ${#base} > maxw )); then
                        v=$(( maxw - ${#base} - 1 ))
                        if (( v > 0 )); then dir="…${dir: -v}"; else dir=""; base="…${base: -(maxw - 1)}"; fi
                    fi
                    if [[ ${fstat[idx]} == A ]]; then sc=$GRN; else sc=$YEL; fi
                    line="${bg} ${ptr}${R}${bg} ${box}${R}${bg}  ${sc}${B}${fstat[idx]}${R}${bg}  ${D}${dir}${R}${bg}${base}"
                    w=$(( ${#dir} + ${#base} + 9 ))
                else
                    line="${bg} ${ptr}${R}${bg} ${box}${R}${bg}  ${YEL}${B}${hashes[idx]}${R}${bg}"
                    w=$(( ${#hashes[idx]} + 6 ))
                fi
                printf '%s%*s%s' "$line" $(( left_w - w )) '' "$R"
            else
                printf '%*s' "$left_w" ''
            fi
            printf ' %s│%s ' "$CYN" "$R"
            (( i < ${#msg_lines[@]} )) && printf '%s' "${msg_lines[i]}"
            printf '\e[K\n'
        done

        txt=""
        (( top > 0 )) && txt+="↑ $top more  "
        (( end < n )) && txt+="↓ $(( n - end )) more"
        if [[ -n $txt ]]; then
            fill=$(( cols - 6 - ${#txt} )); (( fill < 0 )) && fill=0
            printf -v rule '%*s' "$fill" ''; rule=${rule// /─}
            printf ' %s── %s %s%s\n' "$D" "$txt" "$rule" "$R"
        else
            printf ' %s%s%s\n' "$D" "$rule" "$R"
        fi
        # With nothing else to say, FILES mode sums up the selection: "replaced" overwrites a local version
        if [[ -z $note && $mode == files ]] && (( c > 0 )); then
            (( nnew )) && note="$nnew new"
            (( nrep )) && note+="${note:+ · }$nrep replaced"
        fi
        if [[ -n $note ]]; then printf ' %s⚠ %s%s\n' "$YEL" "$note" "$R"; else echo; fi
        if [[ $mode == files ]]; then txt="commits"; line="copy"; else txt="files"; line="pick"; fi
        printf ' %s' "${B}↑↓${R}${D} move${R}  ${B}←→${R}${D} branch${R}  ${B}tab${R}${D} ${txt}${R}  ${B}space${R}${D} toggle${R}  ${B}a${R}${D} all${R}  ${B}d${R}${D} diff${R}  ${B}enter${R}${D} ${line}${R}  ${B}q${R}${D} quit${R}"

        IFS= read -rsn1 k
        note=""
        if [[ $k == $'\e' ]]; then
            rest=""; IFS= read -rsn2 -t 0.05 rest
            case $rest in
                "[A") k=UP ;; "[B") k=DOWN ;; "[C") k=RIGHT ;; "[D") k=LEFT ;;
                "[5") IFS= read -rsn1 -t 0.05 _; k=PGUP ;;
                "[6") IFS= read -rsn1 -t 0.05 _; k=PGDN ;;
                "") k=ESC ;;
                *) k=IGN ;;
            esac
        fi

        case $k in
            UP|k)   (( cur > 0 )) && (( cur-- )) ;;
            DOWN|j) (( cur < n - 1 )) && (( cur++ )) ;;
            PGUP)   (( cur -= vis )); (( cur < 0 )) && cur=0 ;;
            PGDN)   (( cur += vis )); (( cur > n - 1 )) && cur=$(( n - 1 )); (( cur < 0 )) && cur=0 ;;
            LEFT|h|RIGHT|l|$'\t')
                if [[ $k == $'\t' ]]; then
                    if [[ $mode == files ]]; then mode=commits; else mode=files; fi
                elif [[ $k == LEFT || $k == h ]]; then sb=$(( (sb - 1 + nb) % nb ))
                else sb=$(( (sb + 1) % nb )); fi
                if [[ $mode == files ]]; then _gcp_load_files; else _gcp_load; fi
                cur=0; top=0; cached=-1 ;;
            " ")    (( n > 0 )) && checked[cur]=$(( 1 - checked[cur] )) ;;
            a)      v=1; (( c == n )) && v=0
                    for (( i = 0; i < n; i++ )); do checked[i]=$v; done ;;
            d)      if (( n == 0 )); then continue
                    elif [[ $mode == files ]]; then
                        "${gitf[@]}" diff --color=always HEAD "${srcs[sb]}" -- "${files[cur]}" | less -R
                    else git show --color=always "${hashes[cur]}" | less -R; fi
                    tput civis; printf '\e[?7l' ;;
            q|ESC|$'\x03') break ;;
            "")
                if [[ $mode == files ]]; then
                    if (( n == 0 )); then note="nothing to copy from ${srcs[sb]}"; continue; fi
                    if (( c == 0 )); then
                        checked[cur]=1; c=1; nnew=0; nrep=0
                        if [[ ${fstat[cur]} == A ]]; then nnew=1; else nrep=1; fi
                    fi
                    tput cup $(( rows - 1 )) 0; tput el
                    printf ' \e[30;46m COPY \e[0m Copy %d file(s) from %s into %s (%d new, %d replaced)? %s(y/n)%s ' \
                        "$c" "${srcs[sb]}" "$branch" "$nnew" "$nrep" "$B" "$R"
                else
                    if (( n == 0 )); then note="nothing to pick on ${srcs[sb]}"; continue; fi
                    (( c == 0 )) && checked[cur]=1 && c=1
                    tput cup $(( rows - 1 )) 0; tput el
                    printf ' \e[30;42m PICK \e[0m Cherry-pick %d commit(s) from %s into %s? %s(y/n)%s ' \
                        "$c" "${srcs[sb]}" "$branch" "$B" "$R"
                fi
                IFS= read -rsn1 k
                [[ $k == [yYoO] ]] && { go=1; break; }
                ;;
        esac
    done

    printf '\e[?7h'
    tput cnorm; tput rmcup; stty "$old"
    unset -f _gcp_load _gcp_load_files
    (( go )) || return 0

    if [[ $mode == files ]]; then
        # git restore overwrites without asking: a checked file with local work stops everything
        for (( i = 0; i < n; i++ )); do
            (( checked[i] )) || continue
            f=${files[i]}
            if [[ ${fstat[i]} == M ]] && ! "${gitf[@]}" diff --quiet HEAD -- "$f"; then
                printf '%sgcp: %s has uncommitted changes, commit or stash them first%s\n' "$RED" "$f" "$R" >&2
                return 1
            fi
            if [[ ${fstat[i]} == A && ( -e $root/$f || -L $root/$f ) ]]; then
                printf '%sgcp: %s already exists here (untracked), move or remove it first%s\n' "$RED" "$f" "$R" >&2
                return 1
            fi
            picks+=("$f")
        done
        "${gitf[@]}" restore --source="${srcs[sb]}" --staged --worktree -- "${picks[@]}" || return 1
        echo -e "${GRN}Copied ${#picks[@]} file(s) from ${srcs[sb]} into $branch${R} ${D}(staged, not committed)${R}"
        echo -e "${D}Commit them with${R} ${B}gsc${R}"
        return 0
    fi

    if ! git diff --quiet || ! git diff --cached --quiet; then
        echo -e "${RED}gcp: you have uncommitted changes, commit or stash them first${R}" >&2
        return 1
    fi
    for (( i = n - 1; i >= 0; i-- )); do (( checked[i] )) && picks+=("${hashes[i]}"); done
    if git cherry-pick "${picks[@]}"; then
        echo -e "${GRN}Picked ${#picks[@]} commit(s) from ${srcs[sb]} into $branch${R}"
    else
        echo -e "${YEL}gcp: conflict. Fix the files, then 'git add' + 'git cherry-pick --continue'${R}" >&2
        echo -e "${YEL}     or cancel everything with 'git cherry-pick --abort'${R}" >&2
        return 1
    fi
}

unalias gst 2>/dev/null
gst() {
    git rev-parse --is-inside-work-tree &>/dev/null || { echo "not a git repo"; return 1; }
    # Internal helpers are removed once gst returns
    trap 'unset -f _gst_load _gst_same; trap - RETURN' RETURN

    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m'
    local RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' CYN=$'\e[36m'
    local BG=$'\e[48;5;237m'

    # Stashes are listed newest first, so the position in the arrays is the N of stash@{N}
    local -a hashes=() dates=() subjects=()
    local n=0
    _gst_load() {
        hashes=(); dates=(); subjects=()
        local h d s
        while IFS=$'\x1f' read -r h d s; do
            hashes+=("$h"); dates+=("$d"); subjects+=("$s")
        done < <(git stash list --format='%H%x1f%ar%x1f%gs' 2>/dev/null)
        n=${#hashes[@]}
    }
    # Stash numbers shift when another terminal adds or drops one: check before acting on a number
    _gst_same() { [[ $(git rev-parse -q --verify "stash@{$1}" 2>/dev/null) == "${hashes[$1]}" ]]; }

    _gst_load
    (( n == 0 )) && { echo "no stashes"; return 0; }

    local cur=0 top=0 act="" note="" ok=0 cached=-1 cached_w=0 cached_vis=0
    local k rest i idx end cols rows vis left_w right_w maxw rule txt bg ptr line old branch pill frame col
    local -a msg_lines=() dropped=()
    branch=$(git branch --show-current)
    [[ -z $branch ]] && branch=$(git rev-parse --short HEAD)
    old=$(stty -g); stty -echo -isig
    tput smcup; tput civis
    printf '\e[?7l'

    while true; do
        cols=$(tput cols); rows=$(tput lines)
        vis=$(( rows - 6 )); (( vis < 3 )) && vis=3
        left_w=$(( cols * 2 / 5 )); (( left_w < 30 )) && left_w=30
        right_w=$(( cols - left_w - 4 )); (( right_w < 10 )) && right_w=10
        (( cur > n - 1 )) && cur=$(( n - 1 ))
        (( cur < top )) && top=$cur
        (( cur >= top + vis )) && top=$(( cur - vis + 1 ))
        end=$(( top + vis )); (( end > n )) && end=$n

        if (( cached != cur || cached_w != right_w || cached_vis != vis )); then
            msg_lines=("${B}stash@{$cur}${R}  ${D}${dates[cur]}${R}" "")
            # One line more than what fits is enough to know that the diff is cut
            while IFS= read -r line; do msg_lines+=("$line"); done \
                < <(git stash show --include-untracked --patch-with-stat --stat="$right_w" --color=always \
                        "${hashes[cur]}" 2>/dev/null | head -n "$(( vis - 1 ))" | tr -d '\r')
            if (( ${#msg_lines[@]} > vis )); then
                msg_lines=("${msg_lines[@]:0:vis-1}" "${D}… press d for the full diff${R}")
            fi
            cached=$cur; cached_w=$right_w; cached_vis=$vis
        fi

        # The whole frame is built in memory and written in one go to avoid flickering
        pill=$'\e[30;46m STASH \e[0m'
        printf -v line ' %s%sgst%s  %s⎇%s %s%s%s   %s   %s%d/%d%s\e[K\n' \
            "$B" "$CYN" "$R" "$D" "$R" "$B" "$branch" "$R" "$pill" "$D" "$((cur + 1))" "$n" "$R"
        frame=$'\e[H'$line
        printf -v rule '%*s' $(( cols - 2 )) ''; rule=${rule// /─}
        frame+=" ${D}${rule}${R}"$'\e[K\n'

        for (( i = 0; i < vis; i++ )); do
            idx=$(( top + i ))
            if (( idx < end )); then
                bg=""; ptr=" "
                if (( idx == cur )); then bg=$BG; ptr="${CYN}▌"; fi
                txt=${subjects[idx]}
                maxw=$(( left_w - ${#idx} - 5 ))
                (( ${#txt} > maxw )) && txt="${txt:0:maxw-1}…"
                printf -v line '%s %s%s%s %s%s%s  %s%*s%s' "$bg" "$ptr" "$R" "$bg" \
                    "$YEL$B" "$idx" "$R$bg" "$txt" $(( maxw - ${#txt} )) '' "$R"
            else
                printf -v line '%*s' "$left_w" ''
            fi
            frame+="$line ${CYN}│${R} ${msg_lines[i]}${R}"$'\e[K\n'
        done

        txt=""
        (( top > 0 )) && txt+="↑ $top more  "
        (( end < n )) && txt+="↓ $(( n - end )) more"
        txt=${txt%  }
        if [[ -n $txt ]]; then
            i=$(( cols - 6 - ${#txt} )); (( i < 0 )) && i=0
            printf -v line '%*s' "$i" ''
            frame+=" ${D}── ${txt} ${line// /─}${R}"$'\e[K\n'
        else
            frame+=" ${D}${rule}${R}"$'\e[K\n'
        fi
        txt=""; col=""
        if (( ok )); then txt="✓ $note"; col=$GRN
        elif [[ -n $note ]]; then txt="⚠ $note"; col=$YEL; fi
        frame+=" ${col}${txt}${R}"$'\e[K\n'
        frame+=" ${B}↑↓${R}${D} move${R}  ${B}enter${R}${D} apply (keep stash)${R}  ${B}p${R}${D} pop (apply + drop)${R}  ${B}r${R}${D} drop${R}  ${B}d${R}${D} diff${R}  ${B}q${R}${D} quit${R}"
        printf '%s\e[K\e[J' "$frame"

        IFS= read -rsn1 k || k=q
        note=""; ok=0
        if [[ $k == $'\e' ]]; then
            rest=""; IFS= read -rsn2 -t 0.05 rest
            case $rest in
                "[A") k=UP ;; "[B") k=DOWN ;;
                "[5") IFS= read -rsn1 -t 0.05 _; k=PGUP ;;
                "[6") IFS= read -rsn1 -t 0.05 _; k=PGDN ;;
                "") k=ESC ;;
                *) k=IGN ;;
            esac
        fi

        case $k in
            UP|k)   (( cur > 0 )) && (( cur-- )) ;;
            DOWN|j) (( cur < n - 1 )) && (( cur++ )) ;;
            PGUP)   (( cur -= vis )); (( cur < 0 )) && cur=0 ;;
            PGDN)   (( cur += vis )); (( cur > n - 1 )) && cur=$(( n - 1 )) ;;
            d)      git stash show --include-untracked -p --color=always "${hashes[cur]}" | less -R
                    tput civis; printf '\e[?7l' ;;
            q|ESC|$'\x03') break ;;
            ""|p|r|R)
                tput cup $(( rows - 1 )) 0; tput el
                case $k in
                    "") printf ' \e[30;42m APPLY \e[0m Apply stash %d onto %s and keep it? %s(y/n)%s ' "$cur" "$branch" "$B" "$R" ;;
                    p)  printf ' \e[30;43m POP \e[0m Apply stash %d onto %s and drop it? %s(y/n)%s ' "$cur" "$branch" "$B" "$R" ;;
                    *)  printf ' \e[30;41m DROP \e[0m Drop stash %d without applying it? %s(y/n)%s ' "$cur" "$B" "$R" ;;
                esac
                IFS= read -rsn1 rest
                [[ $rest == [yYoO] ]] || continue
                if ! _gst_same "$cur"; then
                    _gst_load; cached=-1; note="the stash list changed, check it and try again"
                    (( n == 0 )) && break
                    continue
                fi
                case $k in
                    "") act=apply; break ;;
                    p)  act=pop; break ;;
                esac
                if git stash drop -q "stash@{$cur}" 2>/dev/null; then
                    dropped+=("${hashes[cur]:0:10}  ${subjects[cur]}")
                    note="stash $cur dropped"; ok=1
                    _gst_load; cached=-1
                    (( n == 0 )) && break
                else
                    note="could not drop stash $cur"
                fi
                ;;
        esac
    done

    printf '\e[?7h'
    tput cnorm; tput rmcup; stty "$old"

    # A dropped stash still exists until git cleans up: its hash is the only way back to it
    if (( ${#dropped[@]} )); then
        echo -e "${GRN}Dropped ${#dropped[@]} stash(es)${R} ${D}(undo with: git stash apply <hash>)${R}"
        printf '  %s\n' "${dropped[@]}"
    fi
    [[ -n $act ]] || return 0

    if git stash "$act" "stash@{$cur}"; then
        txt="Applied stash $cur onto $branch"
        if [[ $act == pop ]]; then txt+=" and dropped it"; else txt+=" (stash kept)"; fi
        echo -e "${GRN}${txt}${R}"
    elif [[ -n $(git diff --name-only --diff-filter=U) ]]; then
        echo -e "${YEL}gst: conflict. Fix the files, then 'git add' them. The stash was kept${R}" >&2
        return 1
    else
        echo -e "${RED}gst: could not $act stash $cur, the stash was kept${R}" >&2
        return 1
    fi
}
