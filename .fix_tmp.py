from pathlib import Path
p = Path("data/local/tools/c/check_batch_run.py"); s = p.read_text(encoding="utf-8")
pairs = [
 ("사용: uv run python check_batch_run.py <회차 'YYYY-MM-DDTHH'> <보고서 파일> <배치 폴더>",
  "사용: uv run python check_batch_run.py <회차 'YYYY-MM-DDTHH'> <보고서 파일> <배치 폴더> [작업 상태 JSON 파일]"),
 ("RUN, REPORT, BATCH = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])",
  "RUN, REPORT, BATCH = sys.argv[1], Path(sys.argv[2]), Path(sys.argv[3])\nTASK_JSON = Path(sys.argv[4]) if len(sys.argv) > 4 else None  # 래퍼(check_batch_run.ps1)가 읽어 넘긴 작업 상태"),
 ("def task_info() -> dict:\n",
  "def task_info() -> dict:\n    if TASK_JSON and TASK_JSON.exists():\n        try:\n            return json.loads(TASK_JSON.read_text(encoding=\"utf-8-sig\"))\n        except ValueError as ex:\n            return {\"error\": f\"작업 상태 파일 읽기 실패: {ex}\"}\n"),
]
for old, new in pairs:
    assert s.count(old) == 1, old[:40]
    s = s.replace(old, new)
p.write_text(s, encoding="utf-8")

w = Path("data/local/tools/c/check_batch_run.ps1"); t = w.read_text(encoding="utf-8")
pairs = [
 ('$taskName = "Gwittim 배치 결과 확인 " + $Run', '$taskName = "Gwittim batch check " + $Run'),
 ("Push-Location $root\n$env:PYTHONIOENCODING = \"utf-8\"\n& $uv run python (Join-Path $root \"data\local\tools\c\check_batch_run.py\") $Run $report $batch\n",
  "# 작업 스케줄러 상태는 여기서 읽어 파일로 넘긴다(파이썬에서 띄운 Windows PowerShell은 ScheduledTasks 모듈을 못 쓸 때가 있음)\n"
  "$taskJson = Join-Path $dir (\"task-\" + $Run.Replace(\":\", \"\") + \".json\")\n"
  "try {\n"
  "    $bt = Get-ScheduledTask | Where-Object { ($_.Actions.Arguments -join ' ') -like '*run_batch.ps1*' } | Select-Object -First 1\n"
  "    $bi = $bt | Get-ScheduledTaskInfo\n"
  "    [pscustomobject]@{ state = [string]$bt.State; last = $bi.LastRunTime.ToString('s'); result = $bi.LastTaskResult } |\n"
  "        ConvertTo-Json | Set-Content -Encoding UTF8 $taskJson\n"
  "} catch {\n"
  "    [pscustomobject]@{ error = $_.Exception.Message } | ConvertTo-Json | Set-Content -Encoding UTF8 $taskJson\n"
  "}\n"
  "Push-Location $root\n$env:PYTHONIOENCODING = \"utf-8\"\n& $uv run python (Join-Path $root \"data\local\tools\c\check_batch_run.py\") $Run $report $batch $taskJson\n"),
]
for old, new in pairs:
    assert t.count(old) == 1, old[:40]
    t = t.replace(old, new)
w.write_bytes(b"\xef\xbb\xbf" + t.replace("\r\n", "\n").replace("\n", "\r\n").encode("utf-8"))
print("ok")
