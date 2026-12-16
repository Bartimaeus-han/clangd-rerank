#!/usr/bin/env bash
# Sorter v6: 수집기가 정답에서 빼던 부류(키워드·짧은 이름)와 '이름을 끝까지 친 상태'를 학습·평가에 넣는다.
#   계기: "int 를 치면 int32_t 가 1위" — 학습 109k건에 정답이 int/bool/return 인 자리가 0건이었다(시험셋도 같은 필터라 안 보였음).
#   v5 와 다른 점(eval_rerank.py 환경 변수, 새 부류는 별도 난수로 뽑는다. 단 스니펫 열쇠로 후보 255개 경계가 달라지고
#   clangd·헤더도 11월과 달라서 기존 부류 자리도 v5 데이터와 완전히 같지는 않다 → v5 도 새 시험셋에서 다시 잰다):
#     EVAL_KW_PER_FILE / EVAL_SHORT_PER_FILE : 키워드 정답, 3글자 미만 이름 정답 자리 (접두어 단계는 이름보다 짧은 것만)
#     EVAL_SNIPPET_KEY=1 : if/for/while/new/delete 같은 스니펫은 라벨(구조)로 구분 — 범위 for / 일반 for 가 따로 후보
#     EVAL_FULL_LEVEL=1  : 정답이 다른 후보의 접두어(int / int32_t)면 이름을 끝까지 친 단계도 만든다
#     EVAL_RESCUE_PER_FILE : 0글자 등 일부 단계에서만 정답이 후보 밖이라 통째로 버리던 자리를 남은 단계로 살린다
#   부류 상한(build_v4/build_fresh): 키워드·짧은 이름·구제 자리 각각 프로젝트(주제)당 상한, 같은 키워드 정답 상한.
#   평가: v5 도 새 시험셋에서 다시 잰다(예전 수치와 비교하지 않는다) + 서빙과 같은 2단계 상위 60 경로(-s2).
# 사용: run_v6.sh collect | data | train | eval | all      (단계별로 다시 돌릴 수 있다)
#   collect : clangd 수집 (CPU만, 약 1.5시간) → ~/work/clangd-rerank/v6/{train_out,train_out2,train_out3,eval_out_fresh}
#   data    : 편향 규칙 선별 + Kev 형식 → kev_data/train_v6.jsonl, 신선 시험셋 v6/eval_fresh + eval_v5.py 입력
#   train   : GPU 학습 (v5 레시피 그대로, 약 7시간) → ext/kev/runs/clangd-0.8b-v6
#   eval    : v5·v6 를 신선 시험셋에서 비교(clangd 상위 60 / 2단계 상위 60) → results/compare-v6-fresh.txt
set -uo pipefail
P="$(cd "$(dirname "$0")" && pwd)"            # 이 저장소 scripts/
R="$(dirname "$P")"                            # 저장소 루트
W=$HOME/work/clangd-rerank
O=${V6_OUT:-$W/v6}                 # 시험 실행 때 바꿀 수 있게
KD=${V6_KDATA:-$W/kev_data}
LIBSRC=${V6_LIBSRC:-$R/train_v4_sources.txt}
TRAIN_ROOTS=${V6_TRAIN_ROOTS:-"$W/train_src $W/train_src2"}
PY="$W/jevenv/bin/python -I"
KPY=$W/ext/kev/.venv/bin/python
JOBS=${JOBS:-6}
export CAND_KEY=insert EVAL_QUAL_PER_FILE=${EVAL_QUAL_PER_FILE:-10} EVAL_SNIPPET_KEY=1 EVAL_FULL_LEVEL=1 \
  EVAL_KW_PER_FILE=${EVAL_KW_PER_FILE:-8} EVAL_SHORT_PER_FILE=${EVAL_SHORT_PER_FILE:-5} EVAL_RESCUE_PER_FILE=${EVAL_RESCUE_PER_FILE:-10}
S2=$R/models/stage2-lgb/stage2_v2_lgb.txt
log(){ echo "[$(date '+%F %T')] $*"; }

collect() {
  mkdir -p $O/train_out $O/train_out2 $O/train_out3 $O/eval_out_fresh
  T=$W/train_src
  run() {  # collect_train.sh 의 라이브러리 6개 (v4 에 들어간 것만): run <이름> <루트> <파일당 상한> <파일...>
    local name=$1 root=$2 per=$3; shift 3
    local files; files=$(IFS=,; echo "$*")
    echo "== $name ($# files) $(EVAL_ROOT="$root" EVAL_TOPDOWN=1 EVAL_PER_FILE=$per EVAL_FILES="$files" $PY $P/eval_rerank.py collect "$O/train_out/$name" 2>&1 | tail -1)"
  }
  log "라이브러리 6개 (train_out)"
  (cd "$T/lua" && printf '%s\n' -xc -std=c99 -I. > compile_flags.txt
   run lua "$T/lua" 50 lapi.c lauxlib.c lbaselib.c lcode.c ldebug.c ldo.c lgc.c llex.c lobject.c lparser.c lstrlib.c ltable.c lvm.c) &
  (cd "$T/zstd" && printf '%s\n' -xc -std=c99 -Ilib -Ilib/common -Ilib/compress -Ilib/decompress > compile_flags.txt
   run zstd "$T/zstd" 50 lib/compress/zstd_compress.c lib/compress/zstd_lazy.c lib/compress/huf_compress.c lib/compress/fse_compress.c lib/decompress/zstd_decompress.c lib/decompress/zstd_decompress_block.c lib/common/entropy_common.c programs/fileio.c programs/zstdcli.c programs/benchzstd.c) &
  (cd "$T/tinyxml2" && printf '%s\n' -xc++ -std=c++17 -I. > compile_flags.txt
   run tinyxml2 "$T/tinyxml2" 120 tinyxml2.cpp xmltest.cpp) &
  (cd "$T/abseil-cpp" && printf '%s\n' -xc++ -std=c++17 -I. > compile_flags.txt
   run abseil "$T/abseil-cpp" 50 absl/strings/ascii.cc absl/strings/charconv.cc absl/strings/cord.cc absl/strings/escaping.cc absl/strings/numbers.cc absl/strings/str_cat.cc absl/strings/str_replace.cc absl/strings/str_split.cc absl/time/time.cc absl/time/duration.cc absl/container/internal/raw_hash_set.cc absl/synchronization/mutex.cc) &
  (cd "$T/json" && printf '%s\n' -xc++ -std=c++17 -Iinclude -Itests/thirdparty/doctest -Itests/src > compile_flags.txt
   run json "$T/json" 40 $(cd "$T/json" && ls tests/src/unit-*.cpp | head -14)) &
  (cd "$T/glm" && printf '%s\n' -xc++ -std=c++17 -I. > compile_flags.txt
   run glm "$T/glm" 40 $(cd "$T/glm" && ls test/core/core_func_*.cpp test/gtc/*.cpp 2>/dev/null | head -14)) &
  wait
  log "라이브러리 18개 (train_out2)"
  grep '^train_out2/' $R/train_v4_sources.txt | cut -d/ -f2 | sort -u | sed "s#^#$T/#" \
    | xargs -P $JOBS -I{} $PY $P/collect_auto.py $O/train_out2 {} 2>&1 | grep -v '^$'
  log "응용 프로젝트 (train_out3, train_src2 전체)"
  ls -d $W/train_src2/*/ | xargs -P $JOBS -I{} $PY $P/collect_auto.py $O/train_out3 {} 2>&1 | grep -v '^$'
  cp $W/train_out3/app_test_pick.json $O/train_out3/
  log "신선 시험셋 (eval_out_fresh)"
  ls -d $W/eval_src_fresh/*/ | xargs -P $JOBS -I{} $PY $P/collect_auto.py $O/eval_out_fresh {} 2>&1 | grep -v '^$'
  log "수집 끝: train_out $(cat $O/train_out/*/samples.jsonl | wc -l) / train_out2 $(cat $O/train_out2/*/samples.jsonl | wc -l) / train_out3 $(cat $O/train_out3/*/samples.jsonl | wc -l) / fresh $(cat $O/eval_out_fresh/*/samples.jsonl | wc -l) 위치"
}

data() {
  log "편향 규칙 선별 (build_v4.py, CAP 100 + QUAL_CAP 15 + KW 8 / SHORT 4 / RESCUE 8, 같은 키워드 2)"
  rm -rf $O/train_out3_sel $O/eval_app
  KW_CAP=8 SHORT_CAP=4 RESCUE_CAP=8 KW_SAME_CAP=2 python3 -I $P/build_v4.py $O/train_out3 $O/train_out3/app_test_pick.json $O/train_out3_sel $O/eval_app | tail -3
  # 라이브러리 24개는 v4 와 같은 목록(경로만 v6 로), 응용은 이번 선별 결과 전부(v4·v5 도 그랬다).
  # 라이브러리(train_out, train_out2)는 build_v4 를 거치지 않으므로 같은 부류 상한을 여기서 건다(filter_extra).
  mkdir -p $O/lib_sel
  { grep -v 'train_out3_sel/' $LIBSRC | sed "s#^train_out#$O/train_out#"; } \
    | while read -r f; do [ -e "$f" ] || { echo "없음: $f" >&2; continue; }
        o=$O/lib_sel/$(echo "$f" | sed "s#^$O/##; s#/samples.jsonl##; s#/#__#g").jsonl
        python3 -I - "$f" "$o" <<'PYEOF'
import json, random, sys, collections
src, dst = sys.argv[1], sys.argv[2]
caps = {"keyword": 8, "short": 4, "rescue": 8}
rows = [json.loads(l) for l in open(src)]
cls = lambda s: s.get("gclass") or ("rescue" if s.get("rescued") else None)
rng = random.Random("extra:" + src)
keep = [s for s in rows if not cls(s)]
for c, cap in caps.items():
    pool = [s for s in rows if cls(s) == c]; rng.shuffle(pool); same = collections.Counter(); got = []
    for s in pool:
        if len(got) >= cap: break
        if c == "keyword":
            if same[s["gold"]] >= 2: continue
            same[s["gold"]] += 1
        got.append(s)
    keep += got
open(dst, "w").writelines(json.dumps(s) + "\n" for s in keep)
PYEOF
        echo "$o"
      done > $O/train_v6_sources.txt
  cat $O/train_out3_sel/sources.txt >> $O/train_v6_sources.txt
  log "Kev 형식: $(wc -l < $O/train_v6_sources.txt) 소스"
  $PY $P/to_kev_jsonl.py $KD/train_v6.jsonl $(cat $O/train_v6_sources.txt) | tail -1
  python3 -I - "$O" <<'PYEOF'
import json, sys, collections
O = sys.argv[1]
c = collections.Counter(); amb = 0; n = 0
g = collections.Counter(); full = 0
for path in open(f"{O}/train_v6_sources.txt").read().split():
    for l in open(path):
        s = json.loads(l); c[s.get("kind", "ident")] += 1
        g[s.get("gclass") or ("rescue" if s.get("rescued") else "기존")] += 1; full += "full_k" in s
print("학습 위치 종류:", {k: f"{v} ({100*v/sum(c.values()):.1f}%)" for k, v in c.most_common()})
print("학습 위치 부류:", {k: f"{v} ({100*v/sum(g.values()):.1f}%)" for k, v in g.most_common()}, "다 친 단계 붙은 자리", full)
PYEOF
  log "신선 시험셋 (build_fresh.py, CAP 90 + QUAL_CAP 15 + KW 20 / SHORT 10 / RESCUE 15, 같은 키워드 3)"
  rm -rf $O/eval_fresh
  KW_CAP=20 SHORT_CAP=10 RESCUE_CAP=15 KW_SAME_CAP=3 CAP=90 FRESH_SRC=$W/eval_src_fresh python3 -I $P/build_fresh.py $O/eval_out_fresh $O/eval_fresh $TRAIN_ROOTS | tail -3
  STAGE2_MODEL=$S2 python3 -I $P/eval_v5.py build $O/eval_fresh/samples.jsonl $KD/test_fresh_v6
}

train() {
  local OUT=clangd-0.8b-v6 DATA=$KD/train_v6.jsonl
  cd $W/ext/kev
  if [ -e "runs/$OUT/adapter_model.safetensors" ]; then log "runs/$OUT 이미 있음"; return 1; fi
  rm -rf "runs/$OUT"
  log "학습 시작 data=$DATA ($(wc -l < $DATA)건) out=runs/$OUT (v5 레시피)"
  PYTHONPATH=. $KPY -m kev.train --data "$DATA" --init_from jaredpalmer/kev-0.8b --out "runs/$OUT" \
    --base Qwen/Qwen3.5-0.8B-Base --epochs 1 --batch 1 --accum 8 --dtype bf16 --checkpointing 1 --max_state 1400 \
    --p_none 0 --p_none_distract 0 --p_distract 0 --device cuda --lr 5e-5
  log "학습 끝"
}

evaluate() {
  cd $W/ext/kev
  export PYTHONPATH=.
  local K=$KD/test_fresh_v6
  for spec in "v5 ins" "v5 s2" "v6 ins" "v6 s2"; do
    set -- $spec
    [ -e runs/clangd-0.8b-$1 ] || { log "건너뜀: runs/clangd-0.8b-$1 없음"; continue; }
    [ -s $W/kev_data/pred-$1-test_fresh_v6-$2.jsonl ] && [ "$(wc -l < $W/kev_data/pred-$1-test_fresh_v6-$2.jsonl)" = "$(wc -l < $K-$2.jsonl)" ] && { log "이미 끝남: $1 $2"; continue; }
    log "평가 $1 ($2)"
    $KPY $P/kev_local_eval.py runs/clangd-0.8b-$1 $K-$2.jsonl $W/kev_data/pred-$1-test_fresh_v6-$2.jsonl > /dev/null 2>$W/kev_data/pred-$1-test_fresh_v6-$2.log
  done
  local args=""
  for m in v5 v6; do
    [ -s $W/kev_data/pred-$m-test_fresh_v6-ins.jsonl ] && args="$args $m=$W/kev_data/pred-$m-test_fresh_v6-ins.jsonl"
    [ -s $W/kev_data/pred-$m-test_fresh_v6-s2.jsonl ] && args="$args $m-s2=$W/kev_data/pred-$m-test_fresh_v6-s2.jsonl"
  done
  python3 -I $P/eval_v5.py report $O/eval_fresh/samples.jsonl $K $args | tee $R/results/compare-v6-fresh.txt
}

case "${1:-}" in
  collect) collect ;;
  data) data ;;
  train) train ;;
  eval) evaluate ;;
  all) collect && data && train && evaluate ;;
  *) sed -n 2,10p "$0"; exit 1 ;;
esac
