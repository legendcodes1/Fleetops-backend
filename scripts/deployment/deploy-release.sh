#!/bin/bash
set -Eeuo pipefail
umask 077
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
unset BASH_ENV ENV CDPATH
APP=/opt/fleetops-hardened
RELEASES=$APP/releases
STATE=/var/lib/fleetops-deploy
VERIFIER=/usr/local/lib/fleetops-deploy/verify_release.py
SERVICE=fleetops
health_host=localhost
upload_id='' sha='' run='' attempt='' digest=''
check_only=0
fail() { printf '%s\n' "$1" >&2; exit "${2:-1}"; }
while (($#)); do
    case "$1" in
        --check) check_only=1; shift ;;
        --upload-id|--commit|--run-id|--run-attempt|--sha256|--health-host)
            (($# >= 2)) || fail 'Missing argument.' 64
            case "$1" in
                --upload-id) upload_id=$2 ;; --commit) sha=$2 ;; --run-id) run=$2 ;;
                --run-attempt) attempt=$2 ;; --sha256) digest=$2 ;; --health-host) health_host=$2 ;;
            esac; shift 2 ;;
        *) fail 'Unknown argument.' 64 ;;
    esac
done
[[ $EUID == 0 ]] || fail 'Run the root-installed helper through authorized sudo.' 77
[[ $health_host =~ ^[A-Za-z0-9][A-Za-z0-9.-]{0,252}$ ]] || fail 'Invalid health Host header.' 64
if (( ! check_only )); then
    [[ $upload_id =~ ^[0-9a-f]{32}$ && $sha =~ ^[0-9a-f]{40}$ && $digest =~ ^[0-9a-f]{64}$ && $run =~ ^[1-9][0-9]{0,19}$ && $attempt =~ ^[1-9][0-9]{0,8}$ ]] || fail 'Invalid release identity.' 64
fi
trusted_dir() { [[ -d $1 && ! -L $1 && $(stat -c %u "$1") == 0 && $(stat -c %a "$1") =~ ^(700|750|755)$ ]]; }
if ! trusted_dir /opt || ! trusted_dir "$APP"; then fail 'Application root must already be a root-owned, non-writable stable directory.' 78; fi
[[ $(uname -m) == x86_64 ]] || fail 'linux-x64 requires x86_64.' 78
id fleetops >/dev/null 2>&1 || fail 'Missing service account.' 78
[[ -e $STATE ]] || install -d -o root -g root -m 700 "$STATE"
[[ -d $STATE && ! -L $STATE && $(stat -c %u "$STATE") == 0 && $(stat -c %a "$STATE") == 700 ]] || fail 'Unsafe deployment state directory.' 78
exec 9>"$STATE/deploy.lock"
flock -n 9 || fail 'Another deployment is running.' 75
[[ -e $RELEASES ]] || install -d -o root -g fleetops -m 750 "$RELEASES"
trusted_dir "$RELEASES" || fail 'Unsafe releases directory.' 78
[[ -f $VERIFIER && ! -L $VERIFIER && $(stat -c %u "$VERIFIER") == 0 && $(stat -c %a "$VERIFIER") =~ ^(600|640|644|700|750|755)$ ]] || fail 'Install the trusted verifier first.' 78
trusted_dir /usr/local/lib/fleetops-deploy || fail 'Unsafe verifier directory.' 78
[[ $(systemctl show "$SERVICE" -p User --value) == fleetops && $(systemctl show "$SERVICE" -p WorkingDirectory --value) == "$APP" ]] || fail 'Unexpected service account/working directory.' 78
start=$(systemctl show "$SERVICE" -p ExecStart --value)
[[ $start == *"argv[]=/usr/bin/dotnet $APP/current/FleetOps.Api.dll ;"* ]] || fail 'Prepare the release-aware ExecStart without changing service hardening.' 78
for hook in ExecCondition ExecStartPre ExecStartPost ExecStop ExecStopPost; do
    [[ -z $(systemctl show "$SERVICE" -p "$hook" --value) ]] || fail 'Activation hooks require manual review; automatic migrations are forbidden.' 78
done
[[ -L $APP/current ]] || fail 'A known-good current release symlink is required; existing files are never migrated automatically.' 78
previous=$(realpath -e "$APP/current")
if [[ $previous != "$RELEASES/"* || $(dirname "$previous") != "$RELEASES" ]] || ! trusted_dir "$previous"; then fail 'Unsafe baseline release.' 78; fi
[[ $(basename "$previous") =~ ^[A-Za-z0-9][A-Za-z0-9._-]{0,150}$ ]] || fail 'Invalid baseline release name.' 78
/usr/bin/python3 -I "$VERIFIER" baseline "$previous"
probe() {
    local code
    code=$(curl --noproxy '*' --silent --fail --max-time 3 --max-redirs 0 -H "Host: $health_host" --output /dev/null --write-out '%{http_code}' "$1") || return 1
    [[ $code == 200 ]]
}
healthy() {
    systemctl is-active --quiet "$SERVICE" &&
        probe http://127.0.0.1:5000/health/live && probe http://127.0.0.1:5000/health/ready &&
        probe http://127.0.0.1:8080/health/live && probe http://127.0.0.1:8080/health/ready
}
wait_healthy() {
    local i pid last='' passes=0
    for ((i=0; i<12; i++)); do
        if healthy; then
            pid=$(systemctl show "$SERVICE" -p MainPID --value)
            if [[ $pid =~ ^[1-9][0-9]*$ ]]; then
                if [[ $pid == "$last" ]]; then passes=$((passes+1)); else passes=1; fi
                last=$pid
                (( passes >= 3 )) && return 0
            else passes=0; fi
        else passes=0; fi
        sleep 2
    done
    return 1
}
healthy || fail 'Baseline is unhealthy; refusing activation.' 78
(( check_only )) && { printf 'Deployment preflight passed.\n'; exit 0; }
release_id=$sha-$run-$attempt
target=$RELEASES/$release_id
[[ ! -e $target && ! -L $target ]] || fail 'Immutable release already exists; use a new verified run/attempt.' 78
old_pid=$(systemctl show "$SERVICE" -p MainPID --value)
[[ $old_pid =~ ^[1-9][0-9]*$ ]] || fail 'Baseline has no running process.' 78
work=$(mktemp -d "$STATE/.work.XXXXXXXX")
stage=$(mktemp -d "$RELEASES/.stage.XXXXXXXX")
activation=0
event() { printf '%s\n' "$1"; logger -t fleetops-deploy -- "$1" || true; }
switch_to() { local link=$APP/.current.$$.${RANDOM}; ln -s -- "$1" "$link" && mv -Tf -- "$link" "$APP/current"; }
finish() {
    local code=$?
    trap - EXIT INT TERM
    set +e
    if (( code != 0 && activation )); then
        event "Activation failed: $release_id; restoring previous application."
        if timeout 120 systemctl stop "$SERVICE" && switch_to "$previous" && systemctl reset-failed "$SERVICE" && timeout 120 systemctl restart "$SERVICE" && wait_healthy; then
            event "Rollback healthy: $release_id."
        else
            event "CRITICAL rollback requires operator intervention: $release_id."
            code=70
        fi
        printf 'failed exit=%s\n' "$code" >"$STATE/$release_id.status"
    fi
    case "$work" in "$STATE"/.work.*) rm -rf -- "$work" ;; esac
    case "$stage" in "$RELEASES"/.stage.*) rm -rf -- "$stage" ;; esac
    exit "$code"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
/usr/bin/python3 -I "$VERIFIER" prepare "$upload_id" "$sha" "$run" "$attempt" "$digest" "$work" "$stage"
(cd "$work" && sha256sum --check --strict "fleetops-api-linux-x64-$sha.tar.gz.sha256")
chown -R root:fleetops "$stage"
find "$stage" -type d -exec chmod 750 {} +
find "$stage" -type f -exec chmod 640 {} +
mv -T -- "$stage" "$target"
install -o root -g root -m 600 "$work/release-manifest.json" "$STATE/$release_id.json"
printf '%s\n' "$previous" >"$STATE/$release_id.previous"
printf 'staged\n' >"$STATE/$release_id.status"
activation=1
timeout 120 systemctl stop "$SERVICE"
[[ $(systemctl show "$SERVICE" -p MainPID --value) == 0 ]] || fail 'Application did not stop; refusing code switch.'
switch_to "$target"
timeout 120 systemctl restart "$SERVICE"
new_pid=$(systemctl show "$SERVICE" -p MainPID --value)
[[ $new_pid =~ ^[1-9][0-9]*$ && $new_pid != "$old_pid" ]] || fail 'Restart did not replace the application process.'
wait_healthy || fail 'New release failed health checks.'
link=$APP/.previous.$$.${RANDOM}
ln -s -- "$previous" "$link"
mv -Tf -- "$link" "$APP/previous"
printf 'success\n' >"$STATE/$release_id.status"
activation=0
event "Deployment healthy: $release_id."
