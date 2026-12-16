### Pet ###

# A companion that lives off your Bash42 commands:
#   command with energy     energy -2, mood +2, xp +1
#   command without energy  mood -5 (it faints at 0)
#   feeding                 food +25
#   digesting, every 5 min  food -2, energy +5 (only when energy isn't full)
#   fading, every 30 min    mood -1, never below 40
#
# The functions below share the pet's fields through bash's dynamic scoping:
# each entry point declares them with "local $_PET42_FIELDS" then calls __pet42_load.

_PET42_FIELDS="animal name food energy mood xp born last faded"
_PET42_TICK=300
_PET42_FADE_TICK=1800
_PET42_FADE_FLOOR=40
_PET42_WAKE_ENERGY=20

__pet42_file()
{
    REPLY="$HOME/.Bash42/.pet"
}

__pet42_now()
{
    REPLY=${EPOCHSECONDS:-$(date +%s)}
}

# Reads the save file and applies the time that went by. Fails if there is no pet.
__pet42_load()
{
    local key value
    animal="" name="" food=0 energy=0 mood=0 xp=0 born=0 last=0 faded=0

    __pet42_file
    [[ -f $REPLY ]] || return 1
    while IFS='=' read -r key value; do
        case $key in
            animal|name) printf -v "$key" '%s' "$value" ;;
            food|energy|mood|xp|born|last|faded)
                [[ $value =~ ^[0-9]{1,12}$ ]] && printf -v "$key" '%d' "$((10#$value))" ;;
        esac
    done < "$REPLY"
    [[ $animal == @(cat|bunny|dog) ]] || return 1
    __pet42_fade
    __pet42_digest
}

__pet42_save()
{
    local file tmp key
    __pet42_file
    file=$REPLY
    tmp="$file.$$"
    for key in $_PET42_FIELDS; do
        printf '%s=%s\n' "$key" "${!key}"
    done 2>/dev/null >| "$tmp" && command mv -f -- "$tmp" "$file"
}

# Mood slowly drops when no command is used, but time alone never makes a pet faint
__pet42_fade()
{
    local now ticks
    __pet42_now
    now=$REPLY
    # Saves from before fading existed have no timestamp: start counting now
    (( faded == 0 || faded > now )) && faded=$now
    ticks=$(( (now - faded) / _PET42_FADE_TICK ))
    (( faded += ticks * _PET42_FADE_TICK ))

    if (( mood > _PET42_FADE_FLOOR )); then
        (( mood -= ticks ))
        (( mood < _PET42_FADE_FLOOR )) && mood=$_PET42_FADE_FLOOR
    fi
    (( mood <= _PET42_FADE_FLOOR )) && faded=$now
    return 0
}

__pet42_digest()
{
    local now ticks
    __pet42_now
    now=$REPLY
    (( last > now )) && last=$now
    ticks=$(( (now - last) / _PET42_TICK ))
    (( last += ticks * _PET42_TICK ))

    while (( ticks > 0 && energy < 100 && food > 0 )); do
        (( food -= 2, energy += 5, ticks-- ))
        (( food < 0 )) && food=0
        (( energy > 100 )) && energy=100
    done
    # Idle time is not banked: digestion restarts when there is something to digest
    (( energy >= 100 || food == 0 )) && last=$now

    (( mood == 0 && energy >= _PET42_WAKE_ENERGY )) && mood=20
    return 0
}

# Level n starts at 25 * n * (n - 1) xp: level 5 at 500, level 10 at 2250
__pet42_level()
{
    REPLY=1
    while (( xp >= 25 * (REPLY + 1) * REPLY )); do
        (( REPLY++ ))
    done
}

__pet42_status()
{
    if   (( mood == 0 ));   then REPLY=fainted
    elif (( energy == 0 )); then REPLY=exhausted
    elif (( food <= 20 ));  then REPLY=hungry
    elif (( mood >= 70 ));  then REPLY=happy
    else                         REPLY=fine
    fi
}

# Usage: __pet42_line animal status
__pet42_line()
{
    case $1-$2 in
        cat-happy)       REPLY="Fine, you may push." ;;
        cat-fine)        REPLY="I was here first." ;;
        cat-hungry)      REPLY="The bowl. Now." ;;
        cat-exhausted)   REPLY="Do not touch me." ;;
        bunny-happy)     REPLY="Again! Again!" ;;
        bunny-fine)      REPLY="What's next?" ;;
        bunny-hungry)    REPLY="Carrot? Carrot?" ;;
        bunny-exhausted) REPLY="Can't... hop..." ;;
        dog-happy)       REPLY="You typed! You typed again!" ;;
        dog-fine)        REPLY="Ready when you are, boss." ;;
        dog-hungry)      REPLY="Is that a bone in your repo?" ;;
        dog-exhausted)   REPLY="Just... one more... fetch..." ;;
        dog-fainted)     REPLY="Playing dead. Please feed." ;;
        *)               REPLY="..." ;;
    esac
}

__pet42_color()
{
    case $1 in
        cat)   REPLY=$'\e[38;5;215m' ;;
        bunny) REPLY=$'\e[38;5;225m' ;;
        dog)   REPLY=$'\e[38;5;180m' ;;
    esac
}

# Usage: __pet42_art animal status level
# Fills PET42_ART, all ASCII. Scarf from level 5, crown from level 10.
__pet42_art()
{
    local scarf='  =====~' crown='   WWW' i
    local -a art=()
    case $1-$2 in
        cat-happy)       art=('  /\_/\'    ' ( ^.^ )'   ' (")(")_/') ;;
        cat-fine)        art=('  /\_/\'    ' ( o.o )'   ' (")(")_,') ;;
        cat-hungry)      art=('  /\_/\'    ' ( O.O )'   ' (")_(") \_/') ;;
        cat-exhausted)   art=('  /\_/\'    ' ( -.- )'   ' (_____)~ z') ;;
        cat-fainted)     art=('  /\_/\'    ' ( x.x )'   ' (_____)__') ;;
        bunny-happy)     art=('  (\_/)'    '  (^.^)'    '  (")(")*') ;;
        bunny-fine)      art=('  (\_,,'    '  (o.o)'    '  (")(")') ;;
        bunny-hungry)    art=('  (\_/)'    '  (O.O)'    '  (")(") \_/') ;;
        bunny-exhausted) art=('  ,,_,,'    '  (-.-)'    '  (")(") z') ;;
        bunny-fainted)   art=('  (")(")'   '  (x.x)'    '  (/ \)') ;;
        dog-happy)       art=('   ___'     ' /|^ ^|\'   ' \|_Y_|/'  ' (")U(")/') ;;
        dog-fine)        art=('   ___'     ' /|o o|\'   ' \|_Y_|/'  ' (")_("),') ;;
        dog-hungry)      art=('   ___'     ' /|O O|\'   ' \|_Y_|/'  ' (")_(") \_/') ;;
        dog-exhausted)   art=('   ___'     ' /|- -|\'   ' \|_Y_|/'  ' (_____), z') ;;
        dog-fainted)     art=(' (")_(")'   ' /| A |\'   ' \|x_x|/') ;;
    esac

    PET42_ART=()
    # Upside down pets have their neck under their paws and have dropped their crown
    local neck=$(( ${#art[@]} - 1 ))
    [[ $1-$2 == @(bunny|dog)-fainted ]] && neck=1
    (( $3 >= 10 )) && [[ $2 != fainted ]] && PET42_ART+=("$crown")
    for (( i = 0; i < ${#art[@]}; i++ )); do
        (( $3 >= 5 && i == neck )) && PET42_ART+=("$scarf")
        PET42_ART+=("${art[i]}")
    done
    if (( $3 >= 10 )) && [[ $2 == fainted ]]; then
        PET42_ART[${#PET42_ART[@]}-1]+="  WWW"
    fi
}

# Usage: __pet42_bar label value max
__pet42_bar()
{
    local full=$(( $2 * 10 / $3 )) color=$'\e[32m' filled empty
    (( $2 > 0 && full == 0 )) && full=1
    (( full <= 5 )) && color=$'\e[33m'
    (( full <= 2 )) && color=$'\e[31m'
    [[ $1 == XP ]] && color=$'\e[36m'
    printf -v filled '%*s' "$full" ''
    printf -v empty '%*s' "$(( 10 - full ))" ''
    printf -v REPLY '%-7s%s%s\e[0;2m%s\e[0m %s/%s' \
        "$1" "$color" "${filled// /█}" "${empty// /░}" "$2" "$3"
}

# Prints the whole card: header, drawing next to the bars, and what the pet says
__pet42_card()
{
    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' EOL=$'\e[K'
    local level status color days i base
    local -a bars=()

    [[ -t 1 ]] || EOL=""
    __pet42_level;  level=$REPLY
    __pet42_status; status=$REPLY
    __pet42_color "$animal"; color=$REPLY
    __pet42_now; days=$(( (REPLY - born) / 86400 ))
    (( days < 0 )) && days=0

    base=$(( 25 * level * (level - 1) ))
    __pet42_bar Food "$food" 100;     bars+=("$REPLY")
    __pet42_bar Energy "$energy" 100; bars+=("$REPLY")
    __pet42_bar Mood "$mood" 100;     bars+=("$REPLY")
    __pet42_bar XP "$(( xp - base ))" "$(( 50 * level ))"; bars+=("$REPLY")

    printf ' %s%s%s the %s  %slvl %d · day %d · %s%s%s\n%s\n' \
        "$B" "$name" "$R" "$animal" "$D" "$level" "$(( days + 1 ))" "$status" "$R" "$EOL" "$EOL"
    __pet42_art "$animal" "$status" "$level"
    for (( i = 0; i < ${#PET42_ART[@]} || i < ${#bars[@]}; i++ )); do
        printf ' %s%-18s%s%s%s\n' "$color" "${PET42_ART[i]}" "$R" "${bars[i]}" "$EOL"
    done
    __pet42_line "$animal" "$status"
    printf '%s\n  "%s"%s\n' "$EOL" "$REPLY" "$EOL"
}

# Feeds the loaded pet and describes the result in REPLY
__pet42_feed()
{
    if (( food >= 100 )); then
        REPLY="$name is full."
        return 0
    fi
    (( food += 25 ))
    (( food > 100 )) && food=100
    if __pet42_save; then
        REPLY="$name eats. Food is now $food/100."
    else
        REPLY="Could not save to ~/.Bash42/.pet"
        return 1
    fi
}

__pet42_screen_on()
{
    stty_old=$(stty -g 2>/dev/null)
    stty -echo -isig 2>/dev/null
    printf '\e[?1049h\e[?25l'
}

__pet42_screen_off()
{
    printf '\e[?25h\e[?1049l'
    if [[ -n $stty_old ]]; then
        stty "$stty_old" 2>/dev/null
    else
        stty sane 2>/dev/null
    fi
}

# Reads one key into REPLY, empty for enter
__pet42_key()
{
    local rest=""
    IFS= read -rsn1 "$@" REPLY || return
    if [[ $REPLY == $'\e' ]]; then
        IFS= read -rsn2 -t 0.05 rest
        case $rest in
            '[C'|'OC') REPLY=RIGHT ;;
            '[D'|'OD') REPLY=LEFT ;;
            '')        REPLY=q ;;
            *)         REPLY=OTHER ;;
        esac
    fi
    return 0
}

__pet42_adopt()
{
    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' CYN=$'\e[36m'
    local -a animals=(cat bunny dog) names=(Moulinette Segfault Malloc)
    local cur=0 i row color mark stty_old picked=0 new_name now

    if [[ ! -t 0 || ! -t 1 ]]; then
        echo "Run pet42 in a terminal to adopt a pet."
        return 1
    fi

    __pet42_screen_on
    while true; do
        printf '\e[H\e[J %s%spet42%s  Who is coming home with you?\n\n' "$B" "$CYN" "$R"
        for (( row = 0; row < 4; row++ )); do
            for (( i = 0; i < 3; i++ )); do
                __pet42_art "${animals[i]}" "$( (( i == cur )) && echo happy || echo fine )" 1
                # Three line pets are pushed down so that all paws are on the ground
                mark=$(( row - 4 + ${#PET42_ART[@]} ))
                color=$D
                (( i == cur )) && { __pet42_color "${animals[i]}"; color=$REPLY; }
                (( mark >= 0 )) && mark=${PET42_ART[mark]} || mark=""
                printf '  %s%-14s%s' "$color" "$mark" "$R"
            done
            printf '\n'
        done
        printf '\n'
        for (( i = 0; i < 3; i++ )); do
            if (( i == cur )); then
                printf '  %s%s  > %-10s%s' "$B" "$CYN" "${animals[i]}" "$R"
            else
                printf '  %s    %-10s%s' "$D" "${animals[i]}" "$R"
            fi
        done
        printf '\n\n %s←→%s choose  %senter%s adopt  %sq%s quit\n' "$B" "$R" "$B" "$R" "$B" "$R"

        __pet42_key || break
        case $REPLY in
            LEFT|h)      (( cur = (cur + 2) % 3 )) ;;
            RIGHT|l)     (( cur = (cur + 1) % 3 )) ;;
            '')          picked=1; break ;;
            q|Q|$'\x03') break ;;
        esac
    done
    __pet42_screen_off
    (( picked )) || return 1

    IFS= read -r -p "Name your ${animals[cur]} [${names[cur]}]: " new_name || { echo; return 1; }
    new_name=${new_name//[[:cntrl:]]/}
    read -r new_name <<< "$new_name"
    new_name=${new_name:0:20}

    __pet42_now; now=$REPLY
    animal=${animals[cur]} name=${new_name:-${names[cur]}}
    food=50 energy=100 mood=50 xp=0 born=$now last=$now faded=$now
    if ! __pet42_save; then
        echo "Could not save to ~/.Bash42/.pet"
        return 1
    fi
}

__pet42_screen()
{
    local R=$'\e[0m' B=$'\e[1m' D=$'\e[2m' msg="" stty_old rc
    __pet42_screen_on
    while __pet42_load; do
        printf '\e[H'
        __pet42_card
        printf '\e[K\n  %s%s%s\e[K\n\e[K\n %sf%s feed  %sq%s quit\e[K\n\e[J' \
            "$D" "$msg" "$R" "$B" "$R" "$B" "$R"

        # The timeout refreshes the bars while the screen stays open
        __pet42_key -t 5
        rc=$?
        (( rc > 128 )) && { msg=""; continue; }
        (( rc != 0 )) && break
        case $REPLY in
            f|F)         __pet42_load && __pet42_feed; msg=$REPLY ;;
            q|Q|$'\x03') break ;;
        esac
    done
    __pet42_screen_off
}

# One line for the welcome banner, nothing without a pet
__pet42_banner()
{
    local $_PET42_FIELDS status color eyes
    __pet42_load || return 0
    __pet42_status; status=$REPLY
    __pet42_color "$animal"; color=$REPLY
    case $status in
        happy) eyes='^.^' ;;
        hungry) eyes='O.O' ;;
        exhausted) eyes='-.-' ;;
        fainted) eyes='x.x' ;;
        *) eyes='o.o' ;;
    esac
    __pet42_line "$animal" "$status"
    printf '  %s(%s)\e[0m \e[1m%s\e[0m: %s\n\n' "$color" "$eyes" "$name" "$REPLY"
}

# Applies one Bash42 command to the pet, and reports the moments worth knowing
__pet42_use()
{
    local $_PET42_FIELDS before
    __pet42_load || return 0
    (( mood == 0 )) && return 0

    if (( energy > 0 )); then
        __pet42_level; before=$REPLY
        (( energy -= 2, mood += 2, xp += 1 ))
        (( energy < 0 )) && energy=0
        (( mood > 100 )) && mood=100
        __pet42_save || return 0
        __pet42_level
        if (( REPLY > before )); then
            case $REPLY in
                5)  printf '%s reached level 5 and got a scarf!\n' "$name" ;;
                10) printf '%s reached level 10 and got a crown!\n' "$name" ;;
                *)  printf '%s reached level %d!\n' "$name" "$REPLY" ;;
            esac
        fi
        if (( energy == 0 )); then
            printf '%s is out of energy. Let it digest, or feed it with: pet42 feed\n' "$name"
        fi
    else
        (( mood -= 5 ))
        (( mood < 0 )) && mood=0
        __pet42_save || return 0
        (( mood == 0 )) && printf '%s fainted! Feed it with: pet42 feed\n' "$name"
    fi
    return 0
}

# Runs before each prompt and looks at the first word of the last command typed.
# It keeps $? intact for whatever the prompt does with it.
__pet42_hook()
{
    local ret=$? entry num cmd rest
    __pet42_file
    [[ -f $REPLY ]] || return "$ret"

    entry=$(HISTTIMEFORMAT='' history 1)
    if [[ -z ${_PET42_LAST+set} ]]; then
        # First prompt of this shell: that entry comes from an older session
        _PET42_LAST=$entry
        return "$ret"
    fi
    [[ $entry == "$_PET42_LAST" ]] && return "$ret"
    _PET42_LAST=$entry

    read -r num cmd rest <<< "$entry"
    cmd=${cmd%%[;&|]*}
    if [[ -z ${_PET42_COMMANDS:-} ]]; then
        _help42_load_entries
        _PET42_COMMANDS=" ${HELP42_NAMES[*]} "
    fi
    if [[ -n $cmd && $cmd != pet42 && $_PET42_COMMANDS == *" $cmd "* ]]; then
        __pet42_use
    fi
    return "$ret"
}

# Usage: pet42 [feed|adopt|help]
pet42()
{
    local $_PET42_FIELDS answer
    case ${1:-} in
        '')
            __pet42_load || __pet42_adopt || return
            if [[ -t 0 && -t 1 ]]; then
                __pet42_screen
            else
                __pet42_card
            fi
            ;;
        feed)
            if ! __pet42_load; then
                echo "You don't have a pet yet. Run pet42 to adopt one."
                return 1
            fi
            __pet42_feed
            answer=$?
            echo "$REPLY"
            return "$answer"
            ;;
        adopt)
            if __pet42_load; then
                read -r -p "Say goodbye to $name and adopt a new pet? [y/N] " answer
                [[ $answer == [yY]* ]] || return 0
            fi
            __pet42_adopt && __pet42_screen
            ;;
        help|-h|--help)
            echo "Usage: pet42 [feed|adopt]"
            echo "  pet42        See your pet, or adopt one the first time"
            echo "  pet42 feed   Give it 25 food, which it slowly turns into energy"
            echo "  pet42 adopt  Replace your pet with a new one"
            ;;
        *)
            echo "pet42: unknown option '$1' (try pet42 help)" >&2
            return 1
            ;;
    esac
}

if [[ $- == *i* && "${PROMPT_COMMAND[*]}" != *__pet42_hook* ]]; then
    PROMPT_COMMAND="__pet42_hook${PROMPT_COMMAND:+$'\n'$PROMPT_COMMAND}"
fi
