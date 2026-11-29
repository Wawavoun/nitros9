# c3env.sh - put the C3 cross compiler on the PATH of this shell.
# Use:  . recipes/ec6809_tools/c3env.sh      (then: c3 hello.c -f=hello)
# Needs C3 built in ../nitros9-languages/c3 (make NITROS9DIR=... runtime).
_c3here=$(cd "$(dirname "${BASH_SOURCE:-$0}")" 2>/dev/null && pwd)
[ -n "$_c3here" ] && [ -d "$_c3here/../../../nitros9-languages/c3" ] || _c3here=$(pwd)
C3BASE=$(cd "$_c3here/../../../nitros9-languages/c3" && pwd)
export C3BASE
PATH="$C3BASE/build/unix/exec:$C3BASE/build/unix/prep:$C3BASE/build/unix/comp:$C3BASE/build/unix/comp1:$C3BASE/build/unix/comp2:$C3BASE/build/unix/optx:$C3BASE/lwbackend:$PATH"
export PATH
unset _c3here
