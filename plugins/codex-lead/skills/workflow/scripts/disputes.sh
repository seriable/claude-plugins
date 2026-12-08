#!/usr/bin/env bash
# 争议的登记与流转。争议的正文（原意见、证据、主控理由）写在 triage.md，这里只记状态；open 的争议阻止合入。
set -euo pipefail
. "$(dirname "$0")/env.sh"
. "$(dirname "$0")/lib.sh"

usage() {
  cat >&2 <<'USAGE'
用法：disputes.sh open <stage> <复核者> <标题>          登记一条争议，分配编号 D-<stage>-NN
      disputes.sh respond <stage> <编号> agree|disagree   记录复核者的回应（每条只一次）；agree 即关闭
      disputes.sh close <stage> <编号> agreed              双方已一致
      disputes.sh close <stage> <编号> user-decided <用户原话>
      disputes.sh list <stage> [--assigned <复核者>]       --assigned 只列该复核者还没回应的 open 争议
USAGE
  exit 1
}

action="${1:-}"
case "$action" in
  open) [[ "$#" = 4 ]] ;;
  respond) [[ "$#" = 4 ]] ;;
  close) [[ "$#" = 4 || "$#" = 5 ]] ;;
  list) [[ "$#" = 2 || ( "$#" = 4 && "$3" = --assigned ) ]] ;;
  *) false ;;
esac || usage
stage="$2"
cl_stage_name "$stage"

if [[ "$action" = list ]]; then
  disputes="$(cl_state_get "$stage" disputes)"
  MSYS2_ARG_CONV_EXCL='*' cl_py -c 'import json, sys
sys.stdout.reconfigure(newline="\n")
items, assigned = json.loads(sys.argv[1]), sys.argv[2]
shown = 0
for number, item in sorted(items.items(), key=lambda pair: int(pair[0])):
    if assigned and (item["reviewer"] != assigned or item["status"] != "open" or item["response"]):
        continue
    shown += 1
    print("\t".join([item["id"], item["status"], item["reviewer"], item["response"] or "-", item["title"]]))
opened = sum(item["status"] == "open" for item in items.values())
print(f"disputes={shown} open={opened}")
' "$disputes" "${4:-}"
  exit 0
fi

result="$(cl_state_op dispute "$stage" "$action" "$3" "$4" "${5:-}"
)"
read -r id status <<<"$result"
echo "已更新阶段 $stage 的争议 $id"
cl_summary "stage=$stage" "dispute=$id" "status=$status"
