### Terminal ###

unalias vsc 2>/dev/null
vsc() {
    code "${1:-.}"
}

# Usage: cln [-n|--dry-run] [-v|--venv] [path]
# Removes build and cache leftovers, using the same "safe to delete" rules as fdata.
# venvs and node_modules are only removed with -v.
cln() {
    local deps=0 dry=0 path=. arg p
    for arg in "$@"; do
        case $arg in
            -v|--venv|venv) deps=1 ;;
            -n|--dry-run)   dry=1 ;;
            *)              path=$arg ;;
        esac
    done

    local -a found=()
    while IFS= read -r -d '' p; do
        _fdata_safe "$p"
        [[ -z $REPLY ]] && continue
        [[ $deps -eq 0 && ${p##*/} == @(node_modules|.venv|venv) ]] && continue
        found+=("$p")
    done < <(find "$path" -name .git -prune -o \( -name __pycache__ -o -name .mypy_cache -o -name .pytest_cache \
                -o -name .ruff_cache -o -name .parcel-cache -o -name .turbo -o -name node_modules -o -name .venv \
                -o -name venv -o -name a.out -o -name '*.o' -o -name '*.pyc' -o -name 'vgcore.*' -o -name 'core.[0-9]*' \) \
                -prune -print0 2>/dev/null)

    if [ ${#found[@]} -eq 0 ]; then
        echo "Nothing to clean"
    elif [ "$dry" -eq 1 ]; then
        echo "Would delete:"
        printf '%s\n' "${found[@]}"
    else
        echo "Deleted:"
        printf '%s\n' "${found[@]}"
        rm -rf -- "${found[@]}"
    fi
}
fm() {
    local target="${1:-$PWD}"
    case "$(uname -s)" in
        Linux*)
            if command -v nautilus &>/dev/null; then
                nautilus --new-window "$target" > /dev/null 2>&1 & disown
            elif command -v dolphin &>/dev/null; then
                dolphin --new-window "$target" > /dev/null 2>&1 & disown
            elif command -v thunar &>/dev/null; then
                thunar --new-window "$target" > /dev/null 2>&1 & disown
            elif command -v xdg-open &>/dev/null; then
                xdg-open "$target" > /dev/null 2>&1 & disown
            else
                echo "No known file manager found."
            fi
            ;;
        Darwin*)
            open -n "$target"
            ;;
        *)
            echo "Unsupported OS: $(uname -s)"
            ;;
    esac
}

# fdata: gsc-like disk usage browser, delete heavy files and folders
_fdata_hs() {
    local k=$1
    if (( k < 1024 )); then REPLY="${k}K"
    elif (( k < 1048576 )); then REPLY="$(( k / 1024 )).$(( k * 10 / 1024 % 10 ))M"
    elif (( k < 1073741824 )); then REPLY="$(( k / 1048576 )).$(( k * 10 / 1048576 % 10 ))G"
    else REPLY="$(( k / 1073741824 )).$(( k * 10 / 1073741824 % 10 ))T"; fi
}

# Sets REPLY to the reason a path is protected, empty if it is safe to delete
_fdata_protected() {
    local p=$1 n=${1##*/} parent=${1%/*}
    REPLY=""
    case $n in
        .ssh|.gnupg|.pki|.password-store|keyrings|*.pem|*.key|*.p12|*.kdbx|id_rsa*|id_ed25519*|id_ecdsa*|.env|.env.*)
            REPLY="keys / credentials" ;;
        .bashrc|.bash_profile|.profile|.zshrc|.bash42|.Bash42|.gitconfig|.vimrc)
            REPLY="shell / tool config" ;;
        .config|.local|.mozilla|.thunderbird|.var)
            REPLY="application data" ;;
        .git)
            REPLY="git history" ;;
        Documents|Desktop|Pictures|Music|Videos)
            [[ $parent == "$HOME" ]] && REPLY="personal folder" ;;
    esac
    [[ -z $REPLY && -d $p/.git ]] && REPLY="git repository"
    [[ -z $REPLY && $p != "$HOME"/* ]] && REPLY="outside your home"
    [[ -z $REPLY && $parent == "$HOME" && $n == .* && $n != .cache ]] && REPLY="hidden config"
    [[ -z $REPLY && ! -w ${parent:-/} ]] && REPLY="no write permission"
}

# Sets REPLY to the reason a path is recommended for deletion (regenerated or leftover), empty otherwise
_fdata_safe() {
    local p=$1 n=${1##*/} parent=${1%/*}
    REPLY=""
    case $n in
        .cache|.npm|.thumbnails)
            [[ $parent == "$HOME" ]] && REPLY="cache, rebuilt when needed" ;;
        __pycache__|.mypy_cache|.pytest_cache|.ruff_cache|.parcel-cache|.turbo)
            REPLY="build cache, rebuilt when needed" ;;
        node_modules)
            REPLY="dependencies, npm install brings them back" ;;
        .venv|venv)
            [[ -f $p/pyvenv.cfg ]] && REPLY="python venv, can be recreated" ;;
        a.out|*.o|*.pyc|vgcore.*|core.[0-9]*)
            [[ -f $p ]] && REPLY="build / crash leftover" ;;
        Trash)
            [[ $parent == */.local/share ]] && REPLY="trash, already deleted files" ;;
        Cache|cache|"Code Cache"|GPUCache|CachedData|ShaderCache|GrShaderCache|DawnCache|"Service Worker")
            [[ $p == "$HOME"/.config/* || $p == "$HOME"/.var/* || $p == "$HOME"/.local/* ]] && REPLY="app cache, rebuilt when needed" ;;
    esac
}

unalias fdata 2>/dev/null
fdata() {
    local dir
    dir=$(cd -- "${1:-$HOME}" 2>/dev/null && pwd -P) || { echo "fdata: no such directory: $1"; return 1; }

    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m'
    local RED=$'\e[31m' GRN=$'\e[32m' YEL=$'\e[33m' BLU=$'\e[34m' CYN=$'\e[36m'
    local BG=$'\e[48;5;237m'

    local -A cache=()
    local -a paths=() sizes=() isdir=() prot=() safe=() marked=() targets=()
    local n=0 cur=0 top=0 total=0 freeable=0 reload=1 from="" keep=0 note=""
    local k rest i c cols rows vis end line bg ptr box flag col name maxw hs bf be f v txt fill rule old pill shown kb p key sum np ans fail frame

    old=$(stty -g); stty -echo -isig
    tput smcup; tput civis
    printf '\e[?7l'

    while true; do
        cols=$(tput cols); rows=$(tput lines)

        if (( reload )); then
            if [[ -z ${cache[$dir]+x} ]]; then
                printf '\e[H\e[J %s%sfdata%s  %sscanning %s …%s' "$B" "$CYN" "$R" "$D" "$dir" "$R"
                cache[$dir]=$(du -akx -d 1 -- "$dir" 2>/dev/null | sort -nr)
            fi
            paths=(); sizes=(); isdir=(); prot=(); safe=(); marked=(); total=0; freeable=0
            while IFS=$'\t' read -r kb p; do
                [[ -z $p ]] && continue
                if [[ $p == "$dir" ]]; then total=$kb; continue; fi
                paths+=("$p"); sizes+=("$kb"); marked+=(0)
                if [[ -d $p && ! -L $p ]]; then isdir+=(1); else isdir+=(0); fi
                _fdata_protected "$p"; txt=$REPLY
                # Only plain or hidden-config items can be recommended, keys/repos/foreign files never are
                if [[ -z $txt || $txt == "hidden config" ]]; then
                    _fdata_safe "$p"
                    [[ -n $REPLY ]] && { txt=""; (( freeable += kb )); }
                else
                    REPLY=""
                fi
                prot+=("$txt"); safe+=("$REPLY")
            done <<< "${cache[$dir]}"
            n=${#paths[@]}; cur=$keep; top=0
            if [[ -n $from ]]; then
                for i in "${!paths[@]}"; do [[ ${paths[i]} == "$from" ]] && cur=$i; done
            fi
            (( cur >= n )) && cur=$(( n - 1 )); (( cur < 0 )) && cur=0
            reload=0; from=""; keep=0
        fi

        vis=$(( rows - 6 )); (( vis < 3 )) && vis=3
        (( cur < top )) && top=$cur
        (( cur >= top + vis )) && top=$(( cur - vis + 1 ))
        end=$(( top + vis )); (( end > n )) && end=$n
        c=0; for i in "${marked[@]}"; do (( c += i )); done
        printf -v rule '%*s' $(( cols - 2 )) ''; rule=${rule// /─}

        # The whole frame is built in memory and written in one go to avoid flickering
        frame=$'\e[H'
        pill=$'\e[30;46m DISK \e[0m'
        shown=$dir; [[ $shown == "$HOME"* ]] && shown="~${shown#"$HOME"}"
        _fdata_hs "$freeable"; hs=""; (( freeable )) && hs=" · $REPLY freeable"
        _fdata_hs "$total"
        txt="$REPLY$hs · $n items · $c marked"
        (( 23 + 10 + ${#txt} > cols )) && txt="$REPLY$hs · $c marked"
        (( 23 + 10 + ${#txt} > cols )) && txt="$REPLY$hs"
        (( 23 + 10 + ${#txt} > cols )) && txt=$REPLY
        v=$(( cols - 23 - ${#txt} )); (( v < 10 )) && v=10
        (( ${#shown} > v )) && shown="…${shown: -v+1}"
        printf -v line ' %s%sfdata%s  %s▤%s %s%s%s   %s   %s%s%s\e[K\n' \
            "$B" "$CYN" "$R" "$D" "$R" "$B" "$shown" "$R" "$pill" "$D" "$txt" "$R"
        frame+=$line
        frame+=" ${D}${rule}${R}"$'\e[K\n'

        maxw=$(( cols - 32 )); (( maxw < 8 )) && maxw=8
        for (( i = top; i < end; i++ )); do
            bg=""; ptr=" "
            (( i == cur )) && { bg=$BG; ptr="${CYN}▌"; }
            if (( marked[i] )); then box="${RED}●"; else box="${D}○"; fi
            if [[ -n ${prot[i]} ]]; then flag="${RED}${B}!"
            elif [[ -n ${safe[i]} ]]; then flag="${GRN}${B}✓"
            else flag=" "; fi
            if (( sizes[i] >= 1048576 )); then col="${YEL}${B}"
            elif (( sizes[i] >= 102400 )); then col=$YEL
            else col=$D; fi
            _fdata_hs "${sizes[i]}"; printf -v hs '%6s' "$REPLY"
            f=0; (( sizes[0] > 0 )) && f=$(( sizes[i] * 10 / sizes[0] ))
            (( f == 0 && sizes[i] > 0 )) && f=1
            printf -v bf '%*s' "$f" ''; bf=${bf// /━}
            printf -v be '%*s' $(( 10 - f )) ''; be=${be// /─}
            name=${paths[i]##*/}
            (( ${#name} > maxw )) && name="${name:0:maxw-1}…"
            if [[ -n ${prot[i]} ]]; then name="${RED}${name}"
            elif [[ -n ${safe[i]} ]]; then name="${GRN}${name}"
            elif (( isdir[i] )); then name="${BLU}${B}${name}"; fi
            (( isdir[i] )) && name+="/"
            frame+="${bg} ${ptr}${R}${bg} ${box}${R}${bg} ${flag}${R}${bg} ${col}${hs}${R}${bg}  ${col}${bf}${R}${bg}${D}${be}${R}${bg}  ${name}"$'\e[K'"${R}"$'\n'
        done
        (( n == 0 )) && { frame+="   ${D}(empty directory)${R}"$'\e[K\n'; (( end++ )); }
        for (( i = end - top; i < vis; i++ )); do frame+=$'\e[K\n'; done

        txt=""
        (( top > 0 )) && txt+="↑ $top more  "
        (( end < n )) && txt+="↓ $(( n - end )) more"
        txt=${txt%  }
        if [[ -n $txt ]]; then
            v=$(( cols - 6 - ${#txt} )); (( v < 0 )) && v=0
            printf -v fill '%*s' "$v" ''; fill=${fill// /─}
            frame+=" ${D}── ${txt} ${fill}${R}"$'\e[K\n'
        else
            frame+=" ${D}${rule}${R}"$'\e[K\n'
        fi

        if (( n > 0 )); then
            shown=${paths[cur]}; [[ $shown == "$HOME"* ]] && shown="~${shown#"$HOME"}"
            v=$(( cols - 3 )); [[ -n ${prot[cur]} ]] && (( v -= ${#prot[cur]} + 15 ))
            [[ -n ${safe[cur]} ]] && (( v -= ${#safe[cur]} + 20 ))
            (( v < 10 )) && v=10
            (( ${#shown} > v )) && shown="…${shown: -v+1}"
            if [[ -n ${prot[cur]} ]]; then
                frame+=" ${D}${shown}${R}  ${RED}${B}! protected: ${prot[cur]}${R}"$'\e[K\n'
            elif [[ -n ${safe[cur]} ]]; then
                frame+=" ${D}${shown}${R}  ${GRN}${B}✓ safe to delete: ${safe[cur]}${R}"$'\e[K\n'
            else
                frame+=" ${D}${shown}${R}"$'\e[K\n'
            fi
        else
            frame+=$'\e[K\n'
        fi
        if [[ $note == deleted* ]]; then frame+=" ${GRN}✓ ${note}${R}"$'\e[K\n'
        elif [[ -n $note ]]; then frame+=" ${YEL}⚠ ${note}${R}"$'\e[K\n'; else frame+=$'\e[K\n'; fi
        # Key help: drop hints that do not fit so the line never wraps, "q quit" always stays
        v=10
        for key in "↑↓ move" "d delete" "space mark" "s safe" "→ open" "← back" "a all" "r rescan"; do
            (( v + ${#key} + 2 > cols )) && break
            frame+=" ${B}${key%% *}${R}${D} ${key#* }${R} "; (( v += ${#key} + 2 ))
        done
        frame+=" ${B}q${R}${D} quit${R}"$'\e[K\e[J'
        printf '%s' "$frame"

        IFS= read -rsn1 k
        note=""
        if [[ $k == $'\e' ]]; then
            rest=""; IFS= read -rsn2 -t 0.05 rest
            case $rest in
                "[3") IFS= read -rsn1 -t 0.05 _; k=DEL ;;
                "[A") k=UP ;; "[B") k=DOWN ;; "[C") k=RIGHT ;; "[D") k=LEFT ;;
                "") k=ESC ;;
                *) k=IGN ;;
            esac
        fi

        case $k in
            $'\x03'|q|ESC) break ;;
            UP|k)   (( cur > 0 )) && (( cur-- )) ;;
            DOWN|j) (( cur < n - 1 )) && (( cur++ )) ;;
            " ")    (( n > 0 )) && { marked[cur]=$(( 1 - marked[cur] )); (( cur < n - 1 )) && (( cur++ )); } ;;
            a)      v=1; (( c == n )) && v=0
                    for (( i = 0; i < n; i++ )); do marked[i]=$v; done ;;
            s)      # Mark every recommended item, or unmark them if they already all are
                    v=0
                    for (( i = 0; i < n; i++ )); do [[ -n ${safe[i]} ]] && (( ! marked[i] )) && v=1; done
                    for (( i = 0; i < n; i++ )); do [[ -n ${safe[i]} ]] && marked[i]=$v; done
                    (( freeable )) || note="nothing recommended to delete here" ;;
            RIGHT|l|"")
                    if (( n > 0 && isdir[cur] )); then dir=${paths[cur]}; reload=1
                    elif (( n > 0 )); then note="${paths[cur]##*/} is not a directory"; fi ;;
            LEFT|h|$'\x7f'|$'\b')
                    if [[ $dir != / ]]; then
                        from=$dir; dir=${dir%/*}; [[ -z $dir ]] && dir=/; reload=1
                    fi ;;
            r)      unset 'cache[$dir]'; keep=$cur; reload=1 ;;
            d|x|DEL)
                    (( n == 0 )) && continue
                    targets=()
                    for (( i = 0; i < n; i++ )); do (( marked[i] )) && targets+=("$i"); done
                    (( ${#targets[@]} == 0 )) && targets=("$cur")
                    sum=0; np=0
                    for i in "${targets[@]}"; do
                        (( sum += sizes[i] ))
                        [[ -n ${prot[i]} ]] && (( np++ ))
                    done
                    _fdata_hs "$sum"
                    if (( ${#targets[@]} == 1 )); then txt=${paths[targets[0]]##*/}; else txt="${#targets[@]} items"; fi
                    # Prompts must fit on one line, including room for the answer
                    v=$(( cols - 30 - ${#REPLY} )); (( np )) && (( v -= 15 ))
                    (( v < 6 )) && v=6
                    (( ${#txt} > v )) && txt="${txt:0:v-1}…"
                    tput cup $(( rows - 1 )) 0; tput el
                    if (( np )); then
                        printf -v ans '%d protected, ' "$np"
                        (( 48 + ${#txt} + ${#REPLY} + ${#ans} > cols )) && ans=""
                        printf ' \e[30;41m DANGER \e[0m Delete %s (%s)? %s%s%s%stype %syes%s: ' \
                            "$txt" "$REPLY" "$RED" "$B" "$ans" "$R" "$B" "$R"
                        stty echo; tput cnorm
                        IFS= read -r ans
                        stty -echo; tput civis
                        [[ $ans == yes ]] || { note="deletion cancelled"; continue; }
                    else
                        printf ' \e[30;41m DELETE \e[0m Delete %s (%s)? %s(y/n)%s ' "$txt" "$REPLY" "$B" "$R"
                        IFS= read -rsn1 k
                        [[ $k == [yYoO] ]] || { note="deletion cancelled"; continue; }
                    fi
                    fail=0
                    for i in "${targets[@]}"; do rm -rf -- "${paths[i]}" 2>/dev/null || (( fail++ )); done
                    for key in "${!cache[@]}"; do
                        [[ $dir == "$key" || $dir == "$key"/* || $key == / ]] && unset 'cache[$key]'
                    done
                    if (( fail )); then note="$fail item(s) could not be fully deleted"
                    else note="deleted $txt, freed $REPLY"; fi
                    keep=$cur; reload=1 ;;
        esac
    done

    printf '\e[?7h'
    tput cnorm; tput rmcup; stty "$old"
}

# Hub: gsc-like full-screen links menu
unalias hub 2>/dev/null
hub() {
	# Internal helpers are removed once hub returns
	trap 'unset -f _hub_cleanup _open_url; trap - RETURN' RETURN
	local labels=(
		"42Next"
		"Dashboard"
		"Cluster Map"
		"Dashboard SFP"
		"RTFM"
		"SteakOverflow"
		"Lockers"
	)
	local urls=(
		"https://intra.42.tech/home/"
		"https://app.42.tech/"
		"https://clustermap.42.tech/"
		"https://dash.42paris.fr/"
		"https://ft42.notion.site/rtfm-stud?v=3409c27081be806f8e2d000c0b234b6b"
		"https://steakoverflow.42paris.fr/"
		"https://dash.42paris.fr/lockers"
	)

	local RED='' GRN='' YEL='' BLU='' CYN='' D='' B='' R='' REV=''
	RED=$'\033[31m' ; GRN=$'\033[32m' ; YEL=$'\033[33m' ; BLU=$'\033[34m' ; CYN=$'\033[36m'
	D=$'\033[2m' ; B=$'\033[1m' ; R=$'\033[0m' ; REV=$'\033[7m'

	local n=${#labels[@]}
	(( n == 0 )) && return 0
	local cur=0 top=0
	local checked=()
	for ((i=0;i<n;i++)); do checked[i]=0; done

	local old stty_old k rest action cols rows vis end rule fill txt

	_hub_cleanup() {
		tput cnorm
		tput rmcup
		stty "$stty_old" 2>/dev/null || stty sane 2>/dev/null
	}

	stty_old=$(stty -g 2>/dev/null || echo '')
	stty -echo -isig || true
	tput smcup
	tput civis

	trap '_hub_cleanup' EXIT INT TERM

	while true; do
		cols=$(tput cols)
		rows=$(tput lines)
		vis=$(( rows - 9 ))
		(( vis < 3 )) && vis=3
		(( cur < top )) && top=$cur
		(( cur >= top + vis )) && top=$(( cur - vis + 1 ))
		end=$(( top + vis ))
		(( end > n )) && end=$n

		printf -v rule '%*s' $(( cols - 2 > 0 ? cols - 2 : 0 )) '' ; rule=${rule// /─}
		printf '\e[H\e[J'
		# compute selected count
		local sel_count=0
		for ((si=0; si<n; si++)); do (( sel_count += checked[si] )); done
		printf ' %s%shub%s  %s⎇%s   %slinks%s   %s%d/%d selected%s\n' "$B" "$CYN" "$R" "$D" "$R" "$B" "$R" "$D" "$sel_count" "$n" "$R"
		printf ' %s%s%s\n' "$D" "$rule" "$R"

		for ((i=top;i<end;i++)); do
			local bg=''
			local ptr=' '
			if [[ $i -eq $cur ]]; then
				# Highlighted row: plain chars inside reverse so reverse covers whole line
				local ptr_plain='▌'
				local box_plain
				if (( checked[i] )); then box_plain='●'; else box_plain='○'; fi
				local label_display="${labels[i]}"
				local maxw=$(( cols - 12 ))
				if (( ${#label_display} > maxw )); then
					label_display="${label_display:0:$((maxw-1))}…"
				fi
				local total_vis=$(( 1 + 1 + 1 + 1 + 2 + ${#label_display} )) # space + ptr + space + box + two spaces + label
				local pad=$(( cols - total_vis ))
				(( pad < 0 )) && pad=0
				printf '%s' "$REV"
				printf ' %s %s  %s' "$ptr_plain" "$box_plain" "$label_display"
				printf '%*s' "$pad" ''
				printf '%s\n' "$R"
			else
				# non-highlighted: compute same visible length and pad so alignment matches highlighted row
				local ptr_colored="${CYN}▌${R}"
				if (( checked[i] )); then box_display="${GRN}●${R}"; else box_display="${D}○${R}"; fi
				label_display="${labels[i]}"
				local maxw=$(( cols - 12 ))
				if (( ${#label_display} > maxw )); then
					label_display="${label_display:0:$((maxw-1))}…"
				fi
				local total_vis=$(( 1 + 1 + 1 + 1 + 2 + ${#label_display} ))
				local pad=$(( cols - total_vis ))
				(( pad < 0 )) && pad=0
				# print: leading space, colored ptr, space, colored box, two spaces, label, padding, reset
				printf '%s' ""
				printf ' '
				printf '%s' "$ptr_colored"
				printf ' '
				printf '%s' "$box_display"
				printf '  %s' "$D"
				printf '%s' "$label_display"
				printf '%*s' "$pad" ''
				printf '%s\n' "$R"
			fi
		done
		for ((i = end - top; i < vis; i++)); do echo; done

		txt=""
		(( top > 0 )) && txt+="↑ $top more  "
		(( end < n )) && txt+="↓ $(( n - end )) more"
		if [[ -n $txt ]]; then
			v=$(( cols - 6 - ${#txt} )); (( v < 0 )) && v=0
			printf -v fill '%*s' "$v" '' ; fill=${fill// /─}
			printf ' %s── %s %s%s\n' "$D" "$txt" "$fill" "$R"
		else
			printf ' %s%s%s\n' "$D" "$rule" "$R"
		fi

		printf ' %s↑↓%s%s move%s  %sspace%s toggle%s  %senter%s open%s  %sq%s quit%s' "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R" "$B" "$R" "$D" "$R"

		IFS= read -rsn1 k || break
		if [[ $k == $'\033' ]]; then
			IFS= read -rsn1 -t 0.05 rest || true
			if [[ $rest == '[' ]]; then
				IFS= read -rsn1 -t 0.05 rest || true
				case $rest in
					'A') k=UP ;; 'B') k=DOWN ;; 'C') k=RIGHT ;; 'D') k=LEFT ;;
					*) k=IGN ;;
				esac
			else
				k=ESC
			fi
		fi

		case $k in
			UP|k) (( cur > 0 )) && (( cur-- )) ;;
			DOWN|j) (( cur < n - 1 )) && (( cur++ )) ;;
			' ') checked[$cur]=$((1 - checked[$cur])) ;;
			'')
				# Enter: open all checked links (or current if none)
				_hub_cleanup
				trap - EXIT INT TERM
				_open_url() {
					local u="$1"
					if command -v xdg-open >/dev/null 2>&1; then
						xdg-open "$u" >/dev/null 2>&1 &
					elif command -v open >/dev/null 2>&1; then
						open "$u" >/dev/null 2>&1 &
					else
						python3 - <<PY >/dev/null 2>&1 &
import webbrowser, sys
webbrowser.open(sys.argv[1])
PY
					fi
				}
				local any=0
				for ((oi=0; oi<n; oi++)); do
					if (( checked[oi] )); then
						_open_url "${urls[oi]}"
						any=1
					fi
				done
				if [[ $any -eq 0 ]]; then
					_open_url "${urls[$cur]}"
				fi
				disown 2>/dev/null || true
				return 0
				;;
			q|Q|ESC) _hub_cleanup; trap - EXIT INT TERM; return 0 ;;
			*) ;;
		esac
	done
}

nav() {
	# Internal helpers are removed once nav returns
	trap 'unset -f _nav_cleanup _nav_read_key _nav_open _nav_is_enter _nav_is_shift_enter _nav_scan _nav_preview_lines _nav_draw _nav_handle_key; trap - RETURN' RETURN
	# ── Charte graphique : cyan/blanc-gras (style welcome42) ─────
	local C_RESET=$'\033[0m'
	local C_DIR=$'\033[1;37m'
	local C_FILE=$'\033[0;36m'
	local C_SEL=$'\033[1;30;46m'
	local C_PATH=$'\033[1;37m'
	local C_HINT=$'\033[2;36m'
	local C_EMPTY=$'\033[2;31m'
	local C_SCROLL=$'\033[0;36m'
	local C_SEP=$'\033[0;36m'
	local C_PRE_DIR=$'\033[2;37m'
	local C_PRE_FILE=$'\033[2;36m'
	local C_PRE_TITLE=$'\033[1;36m'
	local C_PRE_EMPTY=$'\033[2;31m'
	local C_PRE_SEP=$'\033[2;36m'

	local current_dir
	current_dir="$(pwd)"
	local selected=0
	local show_hidden=0
	local help_visible=0
	local status_msg=""
	local -A marked=()
	local -a marked_order=()
	local -a entries=()

	# Terminal size is cached and only re-queried on SIGWINCH, so the
	# render loop never forks tput.
	local nav_resized=1 nav_cols=80 nav_lines=24
	local nav_prev_winch
	nav_prev_winch="$(trap -p WINCH)"

	_nav_cleanup() {
		tput cnorm
		tput rmcup
		stty sane 2>/dev/null
		stty echo 2>/dev/null
		if [[ -n "$nav_prev_winch" ]]; then
			eval "$nav_prev_winch"
		else
			trap - WINCH
		fi
	}
	trap '_nav_cleanup' EXIT INT TERM
	trap '' INT
	trap 'nav_resized=1' WINCH

	_nav_read_key() {
		local __out_name="$1"
		local timeout_seconds="${2:-}"
		local ch seq
		printf -v "$__out_name" '%s' ""
		if [[ -n "$timeout_seconds" ]]; then
			IFS= read -r -s -N 1 -t "$timeout_seconds" ch || return 1
		else
			IFS= read -r -s -N 1 ch || return 1
		fi
		if [[ "$ch" == $'\e' ]]; then
			# Escape sequences arrive in one burst; a lone ESC has nothing after it.
			seq="$ch"
			if IFS= read -r -s -N 1 -t 0.05 ch; then
				seq+="$ch"
				if [[ "$ch" == '[' || "$ch" == 'O' ]]; then
					while IFS= read -r -s -N 1 -t 0.05 ch; do
						seq+="$ch"
						case "$ch" in
							[A-Za-z~]|$'\n'|$'\r')
								break
								;;
						esac
					done
				fi
			fi
			printf -v "$__out_name" '%s' "$seq"
			return 0
		fi
		printf -v "$__out_name" '%s' "$ch"
	}

	_nav_open() {
		local file="$1"
		local ext="${file##*.}"
		case "$ext" in
			sh|bash|zsh|py|js|ts|json|yaml|yml|toml|conf|cfg|ini|			txt|md|rst|csv|log|env|gitignore|dockerfile)
				vim "$file"
				;;
			*)
				xdg-open "$file" &>/dev/null &
				;;
		esac
	}

	_nav_is_enter() {
		local seq="$1"
		[[ "$seq" == $'\n' || "$seq" == $'\r' ]] && return 0
		[[ "$seq" == $'\eOM' || "$seq" == $'\e[13~' || "$seq" == $'\e[13;'* ]] && return 0
		return 1
	}

	_nav_is_shift_enter() {
		local seq="$1"
		[[ "$seq" == *";2"* && "$seq" == *"13"* ]] && return 0
		[[ "$seq" == *"13;2"* ]] && return 0
		[[ "$seq" == *"27;2"* && "$seq" == *"13"* ]] && return 0
		return 1
	}

	tput smcup
	tput civis
	stty -echo -icanon -ixon -ixoff min 1 time 0 2>/dev/null || {
		tput rmcup
		tput cnorm
		stty sane 2>/dev/null
		return 1
	}

	# Fill the array named $1 with the entries of $2: directories first, then
	# everything else, each sorted. Uses globbing so no process is spawned.
	_nav_scan() {
		local -n _nav_out="$1"
		local dir="${2%/}"
		local -a all=() dirs=() files=()
		local f had_nullglob=0 had_dotglob=0
		shopt -q nullglob && had_nullglob=1
		shopt -q dotglob && had_dotglob=1
		shopt -s nullglob
		if [[ "$show_hidden" -eq 1 ]]; then shopt -s dotglob; else shopt -u dotglob; fi
		all=("$dir"/*)
		[[ "$had_nullglob" -eq 1 ]] || shopt -u nullglob
		if [[ "$had_dotglob" -eq 1 ]]; then shopt -s dotglob; else shopt -u dotglob; fi
		for f in "${all[@]}"; do
			case "${f##*/}" in .|..) continue ;; esac
			if [[ -d "$f" && ! -L "$f" ]]; then
				dirs+=("$f")
			else
				files+=("$f")
			fi
		done
		_nav_out=("${dirs[@]}" "${files[@]}")
	}

	# Append the preview of $1 to the caller's right_lines array.
	_nav_preview_lines() {
		local dir="$1"
		local col_w="$2"
		local max_lines="$3"
		local -a items=()
		_nav_scan items "$dir"

		local item_count="${#items[@]}"
		local title_raw=" ${dir##*/}/"
		local max_title=$(( col_w - 2 ))
		[[ ${#title_raw} -gt $max_title ]] && title_raw="${title_raw:0:$max_title}…"
		right_lines+=("${C_PRE_TITLE}${title_raw}${C_RESET}")

		local sep
		printf -v sep '%*s' "$col_w" ''
		right_lines+=("${C_PRE_SEP}${sep// /-}${C_RESET}")

		if [[ "$item_count" -eq 0 ]]; then
			right_lines+=("${C_PRE_EMPTY} (vide)${C_RESET}")
			return
		fi
		local shown=$(( max_lines - 3 ))
		[[ "$shown" -lt 1 ]] && shown=1
		local display=$(( item_count < shown ? item_count : shown ))
		local max_l=$(( col_w - 1 ))
		local j iname ilabel icolor
		for (( j=0; j<display; j++ )); do
			iname="${items[$j]}"
			if [[ -d "$iname" ]]; then
				ilabel=" ${iname##*/}/"
				icolor="$C_PRE_DIR"
			else
				ilabel=" ${iname##*/}"
				icolor="$C_PRE_FILE"
			fi
			[[ ${#ilabel} -gt $max_l ]] && ilabel="${ilabel:0:$max_l}…"
			right_lines+=("${icolor}${ilabel}${C_RESET}")
		done
		if [[ "$item_count" -gt "$display" ]]; then
			right_lines+=("${C_PRE_SEP} … +$(( item_count - display )) élément(s)${C_RESET}")
		fi
	}

	# Render a full frame into one buffer and write it in a single printf.
	# Every line starts with "erase line" instead of being padded to the
	# terminal width, and the frame ends with "erase below", so no visible
	# length has to be computed and stale lines never linger.
	_nav_draw() {
		local dir="$current_dir"
		local sel="$selected"
		local term_cols="$nav_cols"
		local EL=$'\033[K'
		local NL=$'\n'
		local out=$'\033[H'

		local left_w=$(( term_cols / 2 - 3 ))
		[[ "$left_w" -lt 18 ]] && left_w=18
		local right_w=$(( term_cols - left_w - 4 ))
		[[ "$right_w" -lt 16 ]] && right_w=16
		local rule fill txt v i name label preview_dir spaces
		local end=$(( viewport_start + viewport_size ))
		[[ "$end" -gt "$count" ]] && end="$count"

		printf -v rule '%*s' $(( term_cols - 2 )) ''; rule=${rule// /─}
		local bottom_rule_line="${EL} ${C_SEP}${rule}${C_RESET}${NL}"
		local help_line="${EL} ${C_DIR}PRESS ${C_HINT}[${C_DIR}?${C_HINT}]${C_RESET} for help${C_RESET}${NL}"

		# Header: " nav  ⎇ " (8 columns), path, padding, "  N/M entries".
		local display_sel=$(( count > 0 ? sel + 1 : 0 ))
		local suffix_plain="  ${display_sel}/${count} entries"
		local path_display="$dir"
		local path_budget=$(( term_cols - 8 - ${#suffix_plain} - 2 ))
		(( path_budget < 0 )) && path_budget=0
		if (( ${#path_display} > path_budget )); then
			path_display="${path_display: -$path_budget}"
		fi
		local pad_count=$(( term_cols - 8 - ${#path_display} - ${#suffix_plain} ))
		(( pad_count < 0 )) && pad_count=0
		printf -v spaces '%*s' "$pad_count" ''
		out+="${EL} ${C_DIR}${C_PATH}nav${C_RESET}  ${C_HINT}⎇${C_RESET} ${path_display}${spaces}"
		out+="${C_HINT}  ${C_RESET}${display_sel}/${count} entries${C_RESET}${NL}"
		out+="${EL}${C_SEP}${rule}${C_RESET}${NL}"

		if [[ "$count" -eq 0 ]]; then
			out+="${EL}  ${C_EMPTY}(répertoire vide)${C_RESET}${NL}"
			local empty_rows=$(( viewport_size - 2 ))
			[[ "$empty_rows" -lt 1 ]] && empty_rows=1
			for (( i=0; i<empty_rows; i++ )); do
				out+="${EL}${NL}"
			done
			out+="${bottom_rule_line}${help_line}"$'\033[J'
			printf '%s' "$out"
			return
		fi

		if [[ "$help_visible" -eq 1 ]]; then
			preview_dir="$current_dir"
		else
			preview_dir="${entries[$sel]}"
		fi

		local -a left_rendered=()
		local -a right_lines=()
		for (( i=viewport_start; i<end; i++ )); do
			name="${entries[$i]}"
			label="${name##*/}"
			[[ -d "$name" ]] && label+="/"
			if [[ -n "${marked[$i]+x}" ]]; then
				label="● ${label}"
			else
				label="○ ${label}"
			fi
			[[ "$i" -eq "$sel" ]] && label=" ${label}"
			if (( ${#label} > left_w - 5 )); then
				label="${label:0:$(( left_w - 6 ))}…"
			fi
			printf -v spaces '%*s' $(( left_w - ${#label} )) ''
			if [[ "$i" -eq "$sel" ]]; then
				left_rendered+=("${C_SEL}${label}${spaces}${C_RESET}")
			elif [[ -d "$name" ]]; then
				left_rendered+=("${C_DIR}${label}${spaces}${C_RESET}")
			else
				left_rendered+=("${C_FILE}${label}${spaces}${C_RESET}")
			fi
		done

		if [[ "$help_visible" -eq 1 ]]; then
			right_lines+=("${C_PRE_TITLE} Nav keys${C_RESET}")
			right_lines+=("${C_PRE_SEP}────────────────────${C_RESET}")
			right_lines+=(" ${C_PRE_DIR}[↑↓]${C_RESET} move")
			right_lines+=(" ${C_PRE_DIR}[←→]${C_RESET} enter/parent")
			right_lines+=(" ${C_PRE_DIR}[Enter]${C_RESET} open")
			right_lines+=(" ${C_PRE_DIR}[Shift+Enter]${C_RESET} open dir")
			right_lines+=(" ${C_PRE_DIR}[space/s]${C_RESET} toggle mark")
			right_lines+=(" ${C_PRE_DIR}[r]${C_RESET} remove")
			right_lines+=(" ${C_PRE_DIR}[c]${C_RESET} open code")
			right_lines+=(" ${C_PRE_DIR}[x]${C_RESET} execute")
			right_lines+=(" ${C_PRE_DIR}[h]${C_RESET} hidden")
			right_lines+=(" ${C_PRE_DIR}[?]${C_RESET} help")
			right_lines+=(" ${C_PRE_DIR}[q]${C_RESET} quit")
		else
			_nav_preview_lines "$preview_dir" "$right_w" "$viewport_size"
		fi

		local n_left="${#left_rendered[@]}"
		local n_right="${#right_lines[@]}"
		local n_rows=$(( n_left > n_right ? n_left : n_right ))
		[[ "$n_rows" -gt "$viewport_size" ]] && n_rows="$viewport_size"

		local left_blank
		printf -v left_blank '%*s' "$left_w" ''
		for (( i=0; i<n_rows; i++ )); do
			out+="$EL"
			if [[ "$i" -lt "$n_left" ]]; then
				out+="${left_rendered[$i]}"
			else
				out+="$left_blank"
			fi
			out+="${C_PRE_SEP}|${C_RESET}"
			[[ "$i" -lt "$n_right" ]] && out+="${right_lines[$i]}"
			out+="$NL"
		done

		for (( i = n_rows; i < viewport_size; i++ )); do
			out+="${EL}${NL}"
		done

		txt=""
		(( viewport_start > 0 )) && txt+="↑ $viewport_start more  "
		(( end < count )) && txt+="↓ $(( count - end )) more"
		if [[ -n $txt ]]; then
			v=$(( term_cols - 6 - ${#txt} )); (( v < 0 )) && v=0
			printf -v fill '%*s' "$v" ''; fill=${fill// /─}
			out+="${EL} ${C_SEP}── ${txt} ${fill}${C_RESET}${NL}"
		else
			out+="$bottom_rule_line"
		fi

		[[ -n "$status_msg" ]] && out+="${EL} ${C_HINT}${status_msg}${C_RESET}${NL}"
		[[ "$help_visible" -eq 0 ]] && out+="$help_line"

		out+=$'\033[J'
		printf '%s' "$out"
	}

	_nav_handle_key() {
		local key="$1"
		if [[ "$key" == $'\e' ]]; then
			_nav_cleanup
			trap - EXIT INT TERM
			nav_exit_requested=1
			return 1
		fi
		if [[ "$key" == $'\e['* || "$key" == $'\eO'* ]]; then
			if _nav_is_shift_enter "$key"; then
				_nav_cleanup
				trap - EXIT INT TERM
				cd "$current_dir" || return
				nav_exit_requested=1
				return 1
			fi
			if _nav_is_enter "$key"; then
				if [[ "$count" -eq 0 ]]; then
					_nav_cleanup
					trap - EXIT INT TERM
					cd "$current_dir" || return
					nav_exit_requested=1
					return 1
				fi
				local target="${entries[$selected]}"
				if [[ -d "$target" ]]; then
					_nav_cleanup
					trap - EXIT INT TERM
					cd "$target" || return
					nav_exit_requested=1
					return 1
				else
					_nav_cleanup
					trap - EXIT INT TERM
					_nav_open "$target"
					cd "$current_dir" || return
					nav_exit_requested=1
					return 1
				fi
			fi
			case "$key" in
				$'\e[A'|$'\e[1;2A')
					[[ "$selected" -gt 0 ]] && (( selected-- ))
					return 0
					;;
				$'\e[B'|$'\e[1;2B')
					[[ "$count" -gt 0 && "$selected" -lt $(( count - 1 )) ]] && (( selected++ ))
					return 0
					;;
				$'\e[C'|$'\e[1;2C')
					if [[ "$count" -gt 0 && -d "${entries[$selected]}" ]]; then
						current_dir="${entries[$selected]}"
						selected=0
						viewport_start=0
						marked=()
						marked_order=()
					fi
					return 0
					;;
				$'\e[D'|$'\e[1;2D')
					local parent
					parent="$(dirname "$current_dir")"
					if [[ "$parent" != "$current_dir" ]]; then
						local came_from="${current_dir##*/}"
						current_dir="$parent"
						selected=0
						viewport_start=0
						marked=()
						marked_order=()
						_nav_scan entries "$current_dir"
						need_relist=0
						local pi
						for (( pi=0; pi<${#entries[@]}; pi++ )); do
							if [[ "${entries[$pi]##*/}" == "$came_from" ]]; then
								selected="$pi"
								break
							fi
						done
						local pvp_size=$(( nav_lines - 7 ))
						[[ "$pvp_size" -lt 1 ]] && pvp_size=1
						viewport_start=0
						if [[ "$selected" -ge "$pvp_size" ]]; then
							viewport_start=$(( selected - pvp_size + 1 ))
						fi
					fi
					return 0
					;;
				*)
					;;
				esac
		fi

		case "$key" in
			q|Q)
				_nav_cleanup
				trap - EXIT INT TERM
				nav_exit_requested=1
				return 1
				;;
			h|H)
				show_hidden=$(( 1 - show_hidden ))
				selected=0
				viewport_start=0
				marked=()
				marked_order=()
				status_msg="Hidden files: $([[ "$show_hidden" -eq 1 ]] && printf 'on' || printf 'off')"
				need_relist=1
				return 0
				;;
			c|C)
				if [[ "$count" -gt 0 ]]; then
					local open_path
					if [[ -d "${entries[$selected]}" ]]; then
						open_path="${entries[$selected]}"
					else
						open_path="$current_dir"
					fi
					_nav_cleanup
					trap - EXIT INT TERM
					code "$open_path" &>/dev/null &
				fi
				return 0
				;;
			x|X)
				if [[ "$count" -gt 0 && ! -d "${entries[$selected]}" ]]; then
					local target="${entries[$selected]}"
					local ext="${target##*.}"
					local -a cmd=()
					case "$ext" in
						py)
							cmd=(python3 -- "$target")
							;;
						sh|bash|zsh)
							cmd=(bash -- "$target")
							;;
						*)
							if [[ -x "$target" ]]; then
								cmd=("$target")
							else
								cmd=(bash -- "$target")
							fi
							;;
					esac
					tput rmcup
					tput cnorm
					printf 'Exécuter : %s\n' "${cmd[*]}"
					"${cmd[@]}"
					printf "\n[Terminé — appuie sur Entrée]"
					read -r
					stty echo 2>/dev/null
					tput smcup
					tput civis
					need_relist=1
					nav_resized=1
					cache_dir=""
					cache_selected=-1
					cache_viewport=-1
					cache_cols=-1
					cache_lines=-1
				fi
				return 0
				;;
			'?')
				help_visible=$(( 1 - help_visible ))
				status_msg=""
				if [[ "$help_visible" -eq 1 ]]; then
					status_msg="Help visible"
				fi
				need_relist=1
				return 0
				;;
			' ')
				if [[ "$count" -gt 0 ]]; then
					if [[ -n "${marked[$selected]+x}" ]]; then
						unset 'marked[$selected]'
						for idx in "${!marked_order[@]}"; do
							if [[ "${marked_order[$idx]}" == "$selected" ]]; then
								unset 'marked_order[$idx]'
								break
							fi
						done
						status_msg="Selection cleared"
					else
						marked["$selected"]=1
						marked_order+=("$selected")
						status_msg="Selected ${#marked_order[@]} item(s)"
					fi
					need_relist=1
				fi
				return 0
				;;
			s|S)
				if [[ "$count" -gt 0 ]]; then
					if [[ -n "${marked[$selected]+x}" ]]; then
						unset 'marked[$selected]'
						for idx in "${!marked_order[@]}"; do
							if [[ "${marked_order[$idx]}" == "$selected" ]]; then
								unset 'marked_order[$idx]'
								break
							fi
						done
						status_msg="Selection cleared"
					else
						marked["$selected"]=1
						marked_order+=("$selected")
						status_msg="Selected ${#marked_order[@]} item(s)"
					fi
					need_relist=1
				fi
				return 0
				;;
			r|R)
				if [[ "$delete_prompt_active" -eq 1 ]]; then
					status_msg="Deletion already pending"
					return 0
				fi
				if [[ "$count" -eq 0 ]]; then
					status_msg="Nothing to remove"
					return 0
				fi
				local -a remove_targets=()
				if [[ ${#marked_order[@]} -gt 0 ]]; then
					for idx in "${marked_order[@]}"; do
						remove_targets+=("${entries[$idx]}")
					done
				else
					remove_targets+=("${entries[$selected]}")
				fi
				local valid=1
				local target
				for target in "${remove_targets[@]}"; do
					if [[ ! -e "$target" && ! -L "$target" ]]; then
						status_msg="Missing target: ${target##*/}"
						valid=0
						break
					fi
				done
				if [[ "$valid" -eq 0 ]]; then
					return 0
				fi
				# Important items (same detection as fdata) need "yes" typed in full
				local np=0
				for target in "${remove_targets[@]}"; do
					_fdata_protected "$target"
					[[ -n "$REPLY" ]] && (( np++ ))
				done
				delete_prompt_active=1
				need_relist=1
				cache_status=""
				local answer confirmed=0
				if [[ "$np" -gt 0 ]]; then
					local typed=""
					while true; do
						status_msg="${np} protected item(s)! Type yes to delete ${#remove_targets[@]} item(s): ${typed}"
						_nav_draw
						_nav_read_key answer
						case "$answer" in
							$'\n'|$'\r') [[ "$typed" == yes ]] && confirmed=1; break ;;
							$'\e') break ;;
							$'\x7f'|$'\b') typed="${typed%?}" ;;
							?) typed+="$answer" ;;
						esac
					done
				else
					status_msg="Delete ${#remove_targets[@]} item(s)? [y/N]"
					_nav_draw
					while true; do
						_nav_read_key answer
						case "$answer" in
							y|Y) confirmed=1; break ;;
							n|N|$'\e') break ;;
							# Ignore all other keys while the delete confirmation is waiting.
						esac
					done
				fi
				if [[ "$confirmed" -eq 1 ]]; then
					status_msg="Deleted ${#remove_targets[@]} item(s)"
					for target in "${remove_targets[@]}"; do
						rm -rf -- "$target" 2>/dev/null || status_msg="Failed to delete: ${target##*/}"
					done
					marked=()
					marked_order=()
					selected=0
					viewport_start=0
				else
					status_msg="Deletion cancelled"
				fi
				need_relist=1
				delete_prompt_active=0
				return 0
				;;
			$'\n'|$'\r')
				if [[ "$count" -eq 0 ]]; then
					_nav_cleanup
					trap - EXIT INT TERM
					cd "$current_dir" || return
					nav_exit_requested=1
					return 1
				fi
				local target="${entries[$selected]}"
				if [[ -d "$target" ]]; then
					_nav_cleanup
					trap - EXIT INT TERM
					cd "$target" || return
					nav_exit_requested=1
					return 1
				else
					_nav_cleanup
					trap - EXIT INT TERM
					_nav_open "$target"
					cd "$current_dir" || return
					nav_exit_requested=1
					return 1
				fi
				;;
			*)
				status_msg=""
				;;
			esac
		return 0
	}

	local key seq ch
	local nav_exit_requested=0
	local viewport_start=0
	local cache_dir=""
	local cache_selected=-1
	local cache_viewport=-1
	local cache_cols=-1
	local cache_lines=-1
	local cache_status=""
	local cache_help_visible=-1
	local cache_show_hidden=-1
	local delete_prompt_active=0
	local need_relist=1

	while true; do
		if [[ "$nav_resized" -eq 1 ]]; then
			nav_resized=0
			nav_lines="$(tput lines)"
			nav_cols="$(tput cols)"
		fi
		if [[ "$need_relist" -eq 1 || "$current_dir" != "$cache_dir" ]]; then
			_nav_scan entries "$current_dir"
			need_relist=0
		fi
		local count="${#entries[@]}"
		[[ "$count" -eq 0 ]] && selected=0
		[[ "$selected" -ge "$count" && "$count" -gt 0 ]] && selected=$(( count - 1 ))

		local term_lines="$nav_lines" term_cols_now="$nav_cols"
		local viewport_size=$(( term_lines - 7 ))
		[[ "$viewport_size" -lt 1 ]] && viewport_size=1

		if [[ "$selected" -lt "$viewport_start" ]]; then
			viewport_start="$selected"
		elif [[ "$selected" -ge $(( viewport_start + viewport_size )) ]]; then
			viewport_start=$(( selected - viewport_size + 1 ))
		fi

		if [[ "$need_relist" -eq 1 || "$current_dir" != "$cache_dir" || "$selected" -ne "$cache_selected" || "$viewport_start" -ne "$cache_viewport" || "$term_cols_now" -ne "$cache_cols" || "$term_lines" -ne "$cache_lines" || "$status_msg" != "$cache_status" || "$help_visible" -ne "$cache_help_visible" || "$show_hidden" -ne "$cache_show_hidden" ]]; then
			_nav_draw
			cache_dir="$current_dir"
			cache_selected="$selected"
			cache_viewport="$viewport_start"
			cache_cols="$term_cols_now"
			cache_lines="$term_lines"
			cache_status="$status_msg"
			cache_help_visible="$help_visible"
			cache_show_hidden="$show_hidden"
			need_relist=0
		fi

		# Wait for a key (the timeout only lets us notice resizes), then
		# drain whatever is already buffered so key-repeat renders once.
		_nav_read_key key 0.25 || continue
		local -a queued_keys=("$key")
		while read -t 0 && _nav_read_key key; do
			queued_keys+=("$key")
		done
		for key in "${queued_keys[@]}"; do
			_nav_handle_key "$key"
			if [[ "$nav_exit_requested" -eq 1 ]]; then
				return 0
			fi
		done
	done
}

cpal() {
	# Internal helpers are removed once cpal returns
	trap 'unset -f _cpal_build_order _cpal_copy _cpal_make_code _cpal_update_style_name _cpal_cleanup _cpal_draw draw_swatch; trap - RETURN' RETURN
	local selected_color=-1
	local key sequence sequence_part button x y row column color ansi_code copy_status
	local block_row block_column cube_row cube_column style_changed
	local style_flags=0 style_name="Default"
	local -a palette_order=()
	local -a green_slices=(0 3 1 4 2 5)
	local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' REV=$'\e[7m'
	local CYN=$'\e[36m' GRN=$'\e[32m' YEL=$'\e[33m' RED=$'\e[31m' BLU=$'\e[34m'
	local BG=$'\e[48;5;237m'

	_cpal_build_order() {
		local palette_color cube_row cube_column green_slice
		local -a green_slices=(0 3 1 4 2 5)

		for (( palette_color = 0; palette_color < 16; palette_color++ )); do
			palette_order+=("$palette_color")
		done
		for green_slice in "${green_slices[@]}"; do
			for (( cube_row = 0; cube_row < 6; cube_row++ )); do
				for (( cube_column = 0; cube_column < 6; cube_column++ )); do
					palette_order+=("$(( 16 + cube_row * 36 + green_slice * 6 + cube_column ))")
				done
			done
		done
		for (( palette_color = 232; palette_color < 256; palette_color++ )); do
			palette_order+=("$palette_color")
		done
	}

	_cpal_copy() {
		local value="$1"
		if command -v wl-copy >/dev/null 2>&1; then
			printf '%s' "$value" | wl-copy 2>/dev/null
		elif command -v xclip >/dev/null 2>&1; then
			printf '%s' "$value" | xclip -selection clipboard 2>/dev/null
		elif command -v xsel >/dev/null 2>&1; then
			printf '%s' "$value" | xsel --clipboard --input 2>/dev/null
		else
			return 1
		fi
	}

	_cpal_make_code() {
		local style_sequence=""
		[[ $(( style_flags & 2 )) -ne 0 ]] && style_sequence+='1;'
		[[ $(( style_flags & 1 )) -ne 0 ]] && style_sequence+='3;'
		[[ $(( style_flags & 4 )) -ne 0 ]] && style_sequence+='4;'
		[[ $(( style_flags & 8 )) -ne 0 ]] && style_sequence+='2;'
		[[ $(( style_flags & 16 )) -ne 0 ]] && style_sequence+='5;'
		[[ $(( style_flags & 32 )) -ne 0 ]] && style_sequence+='7;'
		[[ $(( style_flags & 64 )) -ne 0 ]] && style_sequence+='8;'
		[[ $(( style_flags & 128 )) -ne 0 ]] && style_sequence+='9;'
		[[ $(( style_flags & 256 )) -ne 0 ]] && style_sequence+='21;'
		[[ $(( style_flags & 512 )) -ne 0 ]] && style_sequence+='53;'
		if [[ -z "$style_sequence" ]]; then
			ansi_code="\\033[38;5;${selected_color}m"
		else
			ansi_code="\\033[${style_sequence}38;5;${selected_color}m"
		fi
	}

	_cpal_update_style_name() {
		style_name=""
		[[ $(( style_flags & 2 )) -ne 0 ]] && style_name="Bold"
		[[ $(( style_flags & 1 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Italic"
		[[ $(( style_flags & 4 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Underline"
		[[ $(( style_flags & 8 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Dim"
		[[ $(( style_flags & 16 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Blink"
		[[ $(( style_flags & 32 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Reverse"
		[[ $(( style_flags & 64 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Conceal"
		[[ $(( style_flags & 128 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Strike"
		[[ $(( style_flags & 256 )) -ne 0 ]] && style_name="${style_name:+$style_name+}DoubleUnderline"
		[[ $(( style_flags & 512 )) -ne 0 ]] && style_name="${style_name:+$style_name+}Overline"
		[[ -z "$style_name" ]] && style_name="Default"
	}

	_cpal_cleanup() {
		tput cnorm; tput rmcup
		printf '\033[?1000l\033[?1006l\033[0m\n'
		stty "$cpal_old" 2>/dev/null || stty echo icanon 2>/dev/null
	}

	_cpal_draw() {
		local palette_color cube_row cube_column block_row block_column green_slice
		local -a green_slices=(0 3 1 4 2 5)
		local draw_swatch
		local cols rule status_label

		draw_swatch() {
			local swatch_color="$1"
			if [[ "$swatch_color" -eq "$selected_color" ]]; then
				printf '\033[48;5;%dm\033[4m   \033[0m' "$swatch_color"
			else
				printf '\033[48;5;%dm   \033[0m' "$swatch_color"
			fi
		}

		cols=$(tput cols)
		printf -v rule '%*s' $(( cols - 2 )) ''
		rule=${rule// /─}

		# Clear the screen and reset the cursor without forcing a scrollback jump
		printf '\e[H\e[J'
		if [[ "$selected_color" -ge 0 ]]; then
			status_label="${selected_color} • ${style_name}"
		else
			status_label="pick a color"
		fi
		printf ' %s%scpal%s  %s⎇%s %s%s%s   %s   %s%s%s\e[K\n' \
			"$B" "$CYN" "$R" "$D" "$R" "$B" "$status_label" "$R" "$D" "$selected_color" "$R" || true
		printf ' %s%s%s\e[K\n' "$D" "$rule" "$R"
		printf 'Standard: '
		for (( palette_color = 0; palette_color < 8; palette_color++ )); do draw_swatch "$palette_color"; done
		printf '\nIntense : '
		for (( palette_color = 8; palette_color < 16; palette_color++ )); do draw_swatch "$palette_color"; done
		printf '\n\n'

		for (( block_row = 0; block_row < 2; block_row++ )); do
			for (( cube_row = 0; cube_row < 6; cube_row++ )); do
				for (( block_column = 0; block_column < 3; block_column++ )); do
					green_slice="${green_slices[$(( block_row * 3 + block_column ))]}"
					for (( cube_column = 0; cube_column < 6; cube_column++ )); do
						palette_color=$(( 16 + cube_row * 36 + green_slice * 6 + cube_column ))
						draw_swatch "$palette_color"
					done
					[[ "$block_column" -lt 2 ]] && printf '   '
				done
				printf '\n'
			done
			[[ "$block_row" -eq 0 ]] && printf '\n'
		done
		printf '\n'
		printf 'Grays:  '
		for (( palette_color = 232; palette_color < 244; palette_color++ )); do draw_swatch "$palette_color"; done
		printf '\n        '
		for (( palette_color = 244; palette_color < 256; palette_color++ )); do draw_swatch "$palette_color"; done
		printf '\n'
		printf 'Style: [1 Default/reset]  [2 %s]  [3 %s]  [4 %s]\n' \
			"$([[ $(( style_flags & 1 )) -ne 0 ]] && printf '*Italic' || printf 'Italic')" \
			"$([[ $(( style_flags & 2 )) -ne 0 ]] && printf '*Bold' || printf 'Bold')" \
			"$([[ $(( style_flags & 4 )) -ne 0 ]] && printf '*Underline' || printf 'Underline')"
		printf '       [5 %s]  [6 %s]  [7 %s]  [8 %s]\n' \
			"$([[ $(( style_flags & 8 )) -ne 0 ]] && printf '*Dim' || printf 'Dim')" \
			"$([[ $(( style_flags & 16 )) -ne 0 ]] && printf '*Blink' || printf 'Blink')" \
			"$([[ $(( style_flags & 32 )) -ne 0 ]] && printf '*Reverse' || printf 'Reverse')" \
			"$([[ $(( style_flags & 64 )) -ne 0 ]] && printf '*Conceal' || printf 'Conceal')"
		printf '       [9 %s]  [0 %s]  [a %s]\n' \
			"$([[ $(( style_flags & 128 )) -ne 0 ]] && printf '*Strike' || printf 'Strike')" \
			"$([[ $(( style_flags & 256 )) -ne 0 ]] && printf '*DoubleUnderline' || printf 'DoubleUnderline')" \
			"$([[ $(( style_flags & 512 )) -ne 0 ]] && printf '*Overline' || printf 'Overline')"

		printf ' %s%s%s\e[K\n' "$D" "$rule" "$R"
		if [[ "$selected_color" -ge 0 ]]; then
			printf ' %s%s%s\e[K\n' "$B" "$style_name" "$R"
			printf ' %s%s%s\e[K\n' "$D" "$ansi_code" "$R"
		else
			printf ' %s%s%s\e[K\n' "$D" "click a swatch to copy its selected style" "$R"
		fi
		printf ' %s%s%s\e[K\n' "$D" "$rule" "$R"
		printf ' %s%s%s  %s%s%s  %s%s%s  %s%s%s  %s%s%s  %s%s%s\e[K\n' \
			"$B" "q" "$R" "$D" "quit" "$R" \
			"$B" "1-0/a" "$R" "$D" "styles" "$R" \
			"$B" "click" "$R" "$D" "copy" "$R" \
			"$B" "r" "$R" "$D" "reset" "$R" || true
	}

	_cpal_build_order
	cpal_old=$(stty -g 2>/dev/null || echo '')
	trap '_cpal_cleanup' EXIT INT TERM
	stty -echo -icanon min 1 time 0 2>/dev/null || {
		trap - EXIT INT TERM
		return 1
	}
	tput smcup; tput civis
	printf '\033[?1000h\033[?1006h'

	while true; do
		_cpal_draw
		IFS= read -r -n1 key

		if [[ "$key" == $'\033' ]]; then
			IFS= read -r -n1 sequence
			if [[ "$sequence" == '[' ]]; then
				IFS= read -r -n1 sequence
				if [[ "$sequence" == '<' ]]; then
					sequence=''
					while IFS= read -r -n1 sequence_part; do
						sequence+="$sequence_part"
						[[ "$sequence_part" == 'M' || "$sequence_part" == 'm' ]] && break
					done
					IFS=';' read -r button x y <<< "${sequence%[Mm]}"
					if [[ "$button" == 0 && "$x" =~ ^[0-9]+$ && "$y" =~ ^[0-9]+$ ]]; then
						color=-1
						style_changed=0
						if [[ "$y" -eq 3 || "$y" -eq 4 ]]; then
							column=$(( (x - 11) / 3 ))
							if [[ "$x" -ge 11 && "$x" -lt 35 && "$column" -lt 8 ]]; then
								color=$(( column + (y - 3) * 8 ))
							fi
						elif [[ "$y" -ge 6 && "$y" -le 11 || "$y" -ge 13 && "$y" -le 18 ]]; then
							block_row=0
							[[ "$y" -ge 13 ]] && block_row=1
							cube_row=$(( y - 6 - block_row * 7 ))
							block_column=$(( (x - 1) / 21 ))
							cube_column=$(( (x - 1 - block_column * 21) / 3 ))
							if [[ "$x" -ge 1 && "$block_column" -lt 3 && "$cube_column" -lt 6 ]]; then
								color=$(( 16 + cube_row * 36 + ${green_slices[$(( block_row * 3 + block_column ))]} * 6 + cube_column ))
							fi
						elif [[ "$y" -eq 20 || "$y" -eq 21 ]]; then
							column=$(( (x - 9) / 3 ))
							if [[ "$x" -ge 9 && "$x" -lt 45 && "$column" -lt 12 ]]; then
								color=$(( 232 + column + (y - 20) * 12 ))
							fi
						elif [[ "$y" -eq 22 ]]; then
							if [[ "$x" -ge 8 && "$x" -lt 25 ]]; then
								style_flags=0
								style_changed=1
							elif [[ "$x" -ge 27 && "$x" -lt 39 ]]; then
								style_flags=$(( style_flags ^ 1 ))
								style_changed=1
							elif [[ "$x" -ge 41 && "$x" -lt 52 ]]; then
								style_flags=$(( style_flags ^ 2 ))
								style_changed=1
							elif [[ "$x" -ge 54 && "$x" -lt 70 ]]; then
								style_flags=$(( style_flags ^ 4 ))
								style_changed=1
							fi
						elif [[ "$y" -eq 23 ]]; then
							if [[ "$x" -ge 8 && "$x" -lt 17 ]]; then style_flags=$(( style_flags ^ 8 )); style_changed=1
							elif [[ "$x" -ge 19 && "$x" -lt 30 ]]; then style_flags=$(( style_flags ^ 16 )); style_changed=1
							elif [[ "$x" -ge 32 && "$x" -lt 45 ]]; then style_flags=$(( style_flags ^ 32 )); style_changed=1
							elif [[ "$x" -ge 47 && "$x" -lt 59 ]]; then style_flags=$(( style_flags ^ 64 )); style_changed=1
							fi
						elif [[ "$y" -eq 24 ]]; then
							if [[ "$x" -ge 8 && "$x" -lt 18 ]]; then style_flags=$(( style_flags ^ 128 )); style_changed=1
							elif [[ "$x" -ge 20 && "$x" -lt 38 ]]; then style_flags=$(( style_flags ^ 256 )); style_changed=1
							elif [[ "$x" -ge 40 && "$x" -lt 51 ]]; then style_flags=$(( style_flags ^ 512 )); style_changed=1
							fi
							_cpal_update_style_name
						fi
						if [[ "$color" -ge 0 ]]; then
							selected_color="$color"
							_cpal_make_code
							_cpal_copy "$ansi_code"
							copy_status="$?"
							if [[ "$copy_status" -ne 0 ]]; then
								printf 'Clipboard unavailable; code: %s\n' "$ansi_code"
							fi
						elif [[ "$style_changed" -eq 1 && "$selected_color" -ge 0 ]]; then
							_cpal_make_code
							_cpal_copy "$ansi_code"
						fi
					fi
				fi
			else
				_cpal_cleanup
				trap - EXIT INT TERM
				return 0
			fi
		elif [[ "$key" == 'q' || "$key" == 'Q' ]]; then
			_cpal_cleanup
			trap - EXIT INT TERM
			return 0
		elif [[ "$key" == 'r' || "$key" == 'R' ]]; then
			style_flags=0
			_cpal_update_style_name
			if [[ "$selected_color" -ge 0 ]]; then
				_cpal_make_code
				_cpal_copy "$ansi_code"
			fi
		elif [[ "$key" == '1' || "$key" == '2' || "$key" == '3' || "$key" == '4' || "$key" == '5' || "$key" == '6' || "$key" == '7' || "$key" == '8' || "$key" == '9' || "$key" == '0' || "$key" == 'a' || "$key" == 'A' ]]; then
			case "$key" in
				1) style_flags=0 ;;
				2) style_flags=$(( style_flags ^ 1 )) ;;
				3) style_flags=$(( style_flags ^ 2 )) ;;
				4) style_flags=$(( style_flags ^ 4 )) ;;
				5) style_flags=$(( style_flags ^ 8 )) ;;
				6) style_flags=$(( style_flags ^ 16 )) ;;
				7) style_flags=$(( style_flags ^ 32 )) ;;
				8) style_flags=$(( style_flags ^ 64 )) ;;
				9) style_flags=$(( style_flags ^ 128 )) ;;
				0) style_flags=$(( style_flags ^ 256 )) ;;
				a|A) style_flags=$(( style_flags ^ 512 )) ;;
			esac
			_cpal_update_style_name
			if [[ "$selected_color" -ge 0 ]]; then
				_cpal_make_code
				_cpal_copy "$ansi_code"
			fi
		fi
	done
}


#!/usr/bin/env bash
# ═══════════════════════════════════════════════════════════════════════════
#  Subnet oracle for Bash42
#  Helps visualize host ranges, subnet masks and network calculations.
#  Usage:
#    iph 192.168.1.10/24              -> full analysis
#    iph 192.168.1.10 255.255.255.0   -> full analysis (IP + mask)
#    iph 255.255.255.0                -> mask info only
#    iph /24                          -> mask info only (CIDR)
#    iph 192.168.1.5/24 192.168.1.200 -> compare 2 IPs (same subnet?)
#    masktable                            -> subnet mask reference table
# ═══════════════════════════════════════════════════════════════════════════

# ─── Colors ──────────────────────────────────────────────────────────────
_nl_reset="\033[0m"; _nl_bold="\033[1m"; _nl_dim="\033[2m"
_nl_cyan="\033[36m"; _nl_green="\033[32m"; _nl_yellow="\033[33m"
_nl_magenta="\033[35m"; _nl_red="\033[31m"; _nl_blue="\033[34m"

_NL_WIDTH=77  # inner content width of the box

# ─── Conversion helpers ──────────────────────────────────────────────────
_nl_ip_to_int() {
    local IFS=.; local a b c d
    read -r a b c d <<< "$1"
    echo $(( (a<<24) + (b<<16) + (c<<8) + d ))
}

_nl_int_to_ip() {
    local ip=$1
    echo "$(( (ip>>24)&255 )).$(( (ip>>16)&255 )).$(( (ip>>8)&255 )).$(( ip&255 ))"
}

_nl_cidr_to_maskint() {
    local cidr=$1
    if [ "$cidr" -lt 0 ] || [ "$cidr" -gt 32 ]; then
        echo -e "${_nl_red}Invalid CIDR: /$cidr (must be between /0 and /32)${_nl_reset}" >&2
        return 1
    fi
    if [ "$cidr" -eq 0 ]; then echo 0; return; fi
    echo $(( (0xFFFFFFFF << (32-cidr)) & 0xFFFFFFFF ))
}

_nl_maskint_to_cidr() {
    local m=$1 cidr=0 i
    for ((i=31; i>=0; i--)); do
        if (( (m>>i)&1 )); then
            cidr=$((cidr+1))
        else
            break
        fi
    done
    echo "$cidr"
}

_nl_byte_to_bin() {
    local n=$1 bin="" i
    for ((i=7; i>=0; i--)); do bin+=$(( (n>>i)&1 )); done
    echo "$bin"
}

_nl_int_to_bin_dotted() {
    local int=$1 out="" s
    for s in 24 16 8 0; do
        out+="$(_nl_byte_to_bin $(( (int>>s)&255 ))).";
    done
    echo "${out%.}"
}

_nl_is_valid_mask() {
    local bin
    bin=$(_nl_int_to_bin_dotted "$1" | tr -d '.')
    [[ $bin =~ ^1*0*$ ]]
}

_nl_int_to_hex() {
    printf '0x%08X\n' "$1"
}

# ─── Historic "class" detection (informational only) ────────────────────
_nl_class_of() {
    local first=$(( ($1>>24)&255 ))
    if   (( first < 128 )); then echo "A"
    elif (( first < 192 )); then echo "B"
    elif (( first < 224 )); then echo "C"
    elif (( first < 240 )); then echo "D (multicast)"
    else echo "E (reserved)"
    fi
}

# ─── Box drawing (pure ASCII width, no wide chars -> reliable alignment) ─
_nl_top()  { printf "${_nl_cyan}+"; printf '%*s' "$_NL_WIDTH" '' | tr ' ' '='; printf "+${_nl_reset}\n"; }
_nl_bot()  { _nl_top; }
_nl_sep()  { _nl_top; }

_nl_title() {
    printf "${_nl_cyan}|${_nl_reset} ${_nl_bold}${_nl_magenta}%-*s${_nl_reset}${_nl_cyan}|${_nl_reset}\n" "$((_NL_WIDTH-1))" "$1"
}

_nl_kv() {
    # $1 label, $2 value, $3 value color (optional)
    local color=${3:-$_nl_green}
    printf "${_nl_cyan}|${_nl_reset} ${_nl_dim}%-22s${_nl_reset} ${color}%-*s${_nl_reset}${_nl_cyan}|${_nl_reset}\n" \
        "$1" "$((_NL_WIDTH-24))" "$2"
}

# ─── Mask-only display ────────────────────────────────────────────────────
_nl_show_mask_info() {
    local mask_int=$1
    local cidr dotted hex bin wildcard_int wildcard nb_hosts

    if ! _nl_is_valid_mask "$mask_int"; then
        printf "${_nl_red}Invalid mask (1-bits not contiguous)${_nl_reset}\n"
        return 1
    fi

    cidr=$(_nl_maskint_to_cidr "$mask_int")
    dotted=$(_nl_int_to_ip "$mask_int")
    hex=$(_nl_int_to_hex "$mask_int")
    bin=$(_nl_int_to_bin_dotted "$mask_int")
    wildcard_int=$(( (~mask_int) & 0xFFFFFFFF ))
    wildcard=$(_nl_int_to_ip "$wildcard_int")

    if (( cidr >= 31 )); then
        nb_hosts=$(( cidr == 32 ? 1 : 2 ))
    else
        nb_hosts=$(( (1 << (32-cidr)) - 2 ))
    fi

    _nl_top
    _nl_title "IPH - Subnet mask"
    _nl_sep
    _nl_kv "CIDR"           "/$cidr" "$_nl_yellow"
    _nl_kv "Dotted decimal" "$dotted"
    _nl_kv "Hexadecimal"    "$hex"
    _nl_kv "Binary"         "$bin"
    _nl_kv "Wildcard"       "$wildcard"
    _nl_kv "Usable hosts"   "$nb_hosts per network"
    _nl_bot
}

# ─── Full IP+mask analysis display ────────────────────────────────────────
_nl_show_full() {
    local ip_int=$1 mask_int=$2
    local cidr dotted_mask net_int bcast_int first_int last_int
    local nb_hosts class ip_bin mask_bin net_bin

    cidr=$(_nl_maskint_to_cidr "$mask_int")
    dotted_mask=$(_nl_int_to_ip "$mask_int")
    net_int=$(( ip_int & mask_int ))
    bcast_int=$(( net_int | ((~mask_int) & 0xFFFFFFFF) ))
    class=$(_nl_class_of "$ip_int")

    if (( cidr >= 31 )); then
        if (( cidr == 32 )); then
            first_int=$ip_int; last_int=$ip_int; nb_hosts=1
        else
            first_int=$net_int; last_int=$bcast_int; nb_hosts=2
        fi
    else
        first_int=$((net_int+1)); last_int=$((bcast_int-1))
        nb_hosts=$(( (1 << (32-cidr)) - 2 ))
    fi

    ip_bin=$(_nl_int_to_bin_dotted "$ip_int")
    mask_bin=$(_nl_int_to_bin_dotted "$mask_int")
    net_bin=$(_nl_int_to_bin_dotted "$net_int")

    _nl_top
    _nl_title "iph - Subnet analysis"
    _nl_sep
    _nl_kv "IP address"        "$(_nl_int_to_ip "$ip_int")" "$_nl_yellow"
    _nl_kv "Mask"               "$dotted_mask  (/$cidr)"
    _nl_kv "Class (info)"       "$class" "$_nl_dim"
    _nl_sep
    _nl_kv "Network address"    "$(_nl_int_to_ip "$net_int")" "$_nl_blue"
    _nl_kv "Broadcast"          "$(_nl_int_to_ip "$bcast_int")" "$_nl_blue"
    _nl_kv "Host range"         "$(_nl_int_to_ip "$first_int") -> $(_nl_int_to_ip "$last_int")" "$_nl_green"
    _nl_kv "Usable hosts"       "$nb_hosts"
    _nl_sep
    _nl_kv "IP (binary)"        "$ip_bin" "$_nl_dim"
    _nl_kv "Mask (binary)"      "$mask_bin" "$_nl_dim"
    _nl_kv "Network (binary)"   "$net_bin" "$_nl_dim"
    _nl_bot
}

# ─── Compare two IPs (same subnet?) ───────────────────────────────────────
_nl_compare() {
    local ip1_int=$1 mask_int=$2 ip2_int=$3

    local net1=$(( ip1_int & mask_int ))
    local net2=$(( ip2_int & mask_int ))
    _nl_sep
    if (( net1 == net2 )); then
        _nl_kv "Comparison" "OK - $(_nl_int_to_ip "$ip2_int") is in the same subnet" "$_nl_green"
    else
        _nl_kv "Comparison" "NO - $(_nl_int_to_ip "$ip2_int") is NOT in this subnet" "$_nl_red"
        _nl_kv "  -> network of IP 2" "$(_nl_int_to_ip "$net2")"
    fi
    _nl_bot
}

# ─── Main function ─────────────────────────────────────────────────────────
iph() {
    if [ $# -eq 0 ]; then
        echo -e "${_nl_yellow}Usage:${_nl_reset}"
        echo "  iph 192.168.1.10/24"
        echo "  iph 192.168.1.10 255.255.255.0"
        echo "  iph 255.255.255.0        # mask only"
        echo "  iph /24                  # mask only"
        echo "  iph 192.168.1.5/24 192.168.1.200   # compare 2 IPs"
        return 1
    fi

    local arg1=$1 arg2=$2
    local ip_int mask_int

    # Case: mask only, /24 form
    if [[ $arg1 =~ ^/([0-9]{1,2})$ ]] && [ $# -eq 1 ]; then
        mask_int=$(_nl_cidr_to_maskint "${BASH_REMATCH[1]}") || return 1
        _nl_show_mask_info "$mask_int"
        return
    fi

    # Case: IP/CIDR
    if [[ $arg1 =~ ^([0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3})/([0-9]{1,2})$ ]]; then
        ip_int=$(_nl_ip_to_int "${BASH_REMATCH[1]}")
        mask_int=$(_nl_cidr_to_maskint "${BASH_REMATCH[2]}") || return 1
        _nl_show_full "$ip_int" "$mask_int"
        if [ -n "$arg2" ] && [[ $arg2 =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
            _nl_compare "$ip_int" "$mask_int" "$(_nl_ip_to_int "$arg2")"
        fi
        return
    fi

    # Case: separate IP + mask
    if [[ $arg1 =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] && [ -n "$arg2" ] \
       && [[ $arg2 =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
        ip_int=$(_nl_ip_to_int "$arg1")
        local maybe_mask_int
        maybe_mask_int=$(_nl_ip_to_int "$arg2")
        if _nl_is_valid_mask "$maybe_mask_int"; then
            _nl_show_full "$ip_int" "$maybe_mask_int"
        else
            echo -e "${_nl_red}'$arg2' is not a valid mask.${_nl_reset}"
            return 1
        fi
        return
    fi

    # Case: mask only, dotted decimal form
    if [[ $arg1 =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]] && [ -z "$arg2" ]; then
        mask_int=$(_nl_ip_to_int "$arg1")
        if _nl_is_valid_mask "$mask_int"; then
            _nl_show_mask_info "$mask_int"
        else
            echo -e "${_nl_yellow}'$arg1' looks like an IP, not a mask.${_nl_reset}"
            echo "  Specify a mask: iph $arg1/24  or  iph $arg1 255.255.255.0"
        fi
        return
    fi

    echo -e "${_nl_red}Unrecognized format.${_nl_reset} Run 'iph' with no argument for help."
    return 1
}

# ─── Mask reference table ──────────────────────────────────────────────────
mask() {
    _nl_top
    _nl_title "IPH - Subnet mask reference table"
    _nl_sep
	printf "${_nl_cyan}|${_nl_reset} ${_nl_bold}%-6s %-17s %-12s %-16s %-14s${_nl_reset}%*s${_nl_cyan}|${_nl_reset}\n" \
		"CIDR" "Mask" "Hex" "Wildcard" "Hosts" 7 ""
    _nl_sep
    local c m_int wc_int hosts
    for c in $(seq 1 32); do
        m_int=$(_nl_cidr_to_maskint "$c")
        wc_int=$(( (~m_int) & 0xFFFFFFFF ))
        if (( c >= 31 )); then hosts=$(( c==32 ? 1 : 2 )); else hosts=$(( (1<<(32-c))-2 )); fi
        printf "${_nl_cyan}|${_nl_reset} %-6s %-17s %-12s %-16s %-14s%*s${_nl_cyan}|${_nl_reset}\n" \
            "/$c" "$(_nl_int_to_ip "$m_int")" "$(_nl_int_to_hex "$m_int" | sed 's/0x//')" \
			"$(_nl_int_to_ip "$wc_int")" "$hosts" 7 ""
    done
    _nl_bot
}
