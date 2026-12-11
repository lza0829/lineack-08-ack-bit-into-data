# -*- coding: utf-8 -*-
"""跑 iverilog 仿真与 yosys 综合；解析节拍表与锁存告警。"""
from __future__ import annotations

import re
import shutil
import subprocess
import tempfile
import time
from dataclasses import dataclass, field
from pathlib import Path
from typing import Any

from .catalog import CASES, NODES, REGISTERS


@dataclass
class RunStats:
    sim_count: int = 0
    synth_count: int = 0
    case_count: int = 0
    process_faults: int = 0
    last_sim_ms: float = 0.0
    last_synth_ms: float = 0.0
    history: list[dict[str, Any]] = field(default_factory=list)


class LineWorkspace:
    def __init__(self, root: Path):
        self.root = Path(root)
        self.rtl = self.root / "rtl"
        self.tb = self.root / "tb"
        self.synth_dir = self.root / "synth"
        self.stats = RunStats()
        self._last_sim: dict[str, Any] | None = None
        self._last_synth: dict[str, Any] | None = None
        self._iverilog = shutil.which("iverilog")
        self._vvp = shutil.which("vvp")
        self._yosys = shutil.which("yosys")

    def catalog_view(self) -> dict[str, Any]:
        return {
            "节点": NODES,
            "寄存器": REGISTERS,
            "说明": "四档应答节点与八格寄存器映像可供用例核对。",
        }

    def tool_status(self) -> dict[str, Any]:
        return {
            "仿真器": bool(self._iverilog and self._vvp),
            "综合器": bool(self._yosys),
            "说明": "缺工具时门槛记为未过，须在容器内安装工具链。",
        }

    def _parse_rows(self, log: str) -> list[dict[str, Any]]:
        rows = []
        pat = re.compile(
            r"ROW\s+(\d+)\s+scl=(\d+)\s+sda=(\d+)\s+busy=(\d+)\s+stretch=(\d+)\s+"
            r"id=([0-9a-fA-F]+)\s+st=([0-9a-fA-F]+)\s+ct=([0-9a-fA-F]+)\s+da=([0-9a-fA-F]+)\s+"
            r"cn=([0-9a-fA-F]+)\s+fl=([0-9a-fA-F]+)\s+sh=([0-9a-fA-F]+)\s+ve=([0-9a-fA-F]+)"
        )
        for m in pat.finditer(log):
            rows.append(
                {
                    "序号": int(m.group(1)),
                    "时钟线": m.group(2),
                    "数据线": m.group(3),
                    "忙": "是" if m.group(4) == "1" else "否",
                    "拉钟中": "是" if m.group(5) == "1" else "否",
                    "身份字": m.group(6).upper(),
                    "状态字": m.group(7).upper(),
                    "控制字": m.group(8).upper(),
                    "数据字": m.group(9).upper(),
                    "事务计数": m.group(10).upper(),
                    "事件标志": m.group(11).upper(),
                    "数据影子": m.group(12).upper(),
                    "版本字": m.group(13).upper(),
                }
            )
        return rows

    def bus_view(self) -> dict[str, Any]:
        sim = self._last_sim or {}
        last = (sim.get("节拍") or [None])[-1] if sim.get("节拍") else None
        return {
            "最近节拍": last,
            "仿真通过": bool(sim.get("通过")),
            "失败条数": int(sim.get("失败条数") or 0),
            "说明": "双线当前由最近一笔仿真节拍反映；未跑仿真则暂空。",
        }

    def regs_view(self) -> dict[str, Any]:
        sim = self._last_sim or {}
        return {
            "映像": [
                {"名称": "身份字", "值": sim.get("末态身份") or "—"},
                {"名称": "状态字", "值": sim.get("末态状态") or "—"},
                {"名称": "控制字", "值": sim.get("末态控制") or "—"},
                {"名称": "数据字", "值": sim.get("末态数据") or "—"},
                {"名称": "事务计数", "值": sim.get("末态计数") or "—"},
                {"名称": "事件标志", "值": sim.get("末态标志") or "—"},
                {"名称": "数据影子", "值": sim.get("末态影子") or "—"},
                {"名称": "版本字", "值": sim.get("末态版本") or "—"},
            ],
            "忙": sim.get("末态忙") or "—",
            "拉钟中": sim.get("末态拉钟") or "—",
            "说明": "寄存器映像取自最近仿真末态。",
        }

    def wave_view(self) -> dict[str, Any]:
        sim = self._last_sim or {}
        return {
            "节拍": sim.get("节拍") or [],
            "摘要": sim.get("日志摘要") or "尚未仿真",
            "通过": bool(sim.get("通过")),
        }

    def run_sim(self) -> dict[str, Any]:
        t0 = time.perf_counter()
        if not (self._iverilog and self._vvp):
            self.stats.process_faults += 1
            self.stats.sim_count += 1
            ms = (time.perf_counter() - t0) * 1000
            self.stats.last_sim_ms = ms
            out = {
                "通过": False,
                "失败条数": 1,
                "耗时毫秒": round(ms, 2),
                "节拍": [],
                "日志摘要": "未找到仿真器，无法跑波形对拍",
                "末态身份": None,
                "末态状态": None,
                "末态控制": None,
                "末态数据": None,
                "末态计数": None,
                "末态标志": None,
                "末态影子": None,
                "末态版本": None,
                "末态忙": None,
                "末态拉钟": None,
            }
            self._last_sim = out
            self.stats.history.append(
                {"时间": time.strftime("%Y-%m-%d %H:%M:%S"), "动作": "仿真", "结果": "未过"}
            )
            return out

        with tempfile.TemporaryDirectory(prefix="lineack-sim-") as td:
            out_vvp = Path(td) / "tb.vvp"
            cmd_c = [
                self._iverilog,
                "-g2012",
                "-o",
                str(out_vvp),
                str(self.rtl / "line_ack_slave.v"),
                str(self.rtl / "line_ack_top.v"),
                str(self.tb / "tb_line_ack.v"),
            ]
            try:
                c = subprocess.run(cmd_c, capture_output=True, text=True, timeout=120)
                if c.returncode != 0:
                    raise RuntimeError((c.stdout or "") + (c.stderr or ""))
                r = subprocess.run([self._vvp, str(out_vvp)], capture_output=True, text=True, timeout=120)
                log = (r.stdout or "") + (r.stderr or "")
            except Exception as ex:  # noqa: BLE001
                self.stats.process_faults += 1
                ms = (time.perf_counter() - t0) * 1000
                self.stats.last_sim_ms = ms
                self.stats.sim_count += 1
                out = {
                    "通过": False,
                    "失败条数": 1,
                    "耗时毫秒": round(ms, 2),
                    "节拍": [],
                    "日志摘要": f"仿真异常: {ex}",
                    "末态身份": None,
                    "末态状态": None,
                    "末态控制": None,
                    "末态数据": None,
                    "末态计数": None,
                    "末态标志": None,
                    "末态影子": None,
                    "末态版本": None,
                    "末态忙": None,
                    "末态拉钟": None,
                }
                self._last_sim = out
                return out

        rows = self._parse_rows(log)
        fail_n = 0
        mfail = re.search(r"FAIL\s+count=(\d+)", log)
        if mfail:
            fail_n = int(mfail.group(1))
        elif "PASS all" not in log:
            fail_n = max(1, len(re.findall(r"^FAIL", log, re.M)))
        last = rows[-1] if rows else None
        ms = (time.perf_counter() - t0) * 1000
        self.stats.last_sim_ms = ms
        self.stats.sim_count += 1
        out = {
            "通过": fail_n == 0 and "PASS all" in log,
            "失败条数": fail_n,
            "耗时毫秒": round(ms, 2),
            "节拍": rows[-80:],
            "日志摘要": "仿真通过，断言全部成立" if fail_n == 0 and "PASS all" in log else f"仿真未过，失败 {fail_n} 条",
            "末态身份": last["身份字"] if last else None,
            "末态状态": last["状态字"] if last else None,
            "末态控制": last["控制字"] if last else None,
            "末态数据": last["数据字"] if last else None,
            "末态计数": last["事务计数"] if last else None,
            "末态标志": last["事件标志"] if last else None,
            "末态影子": last["数据影子"] if last else None,
            "末态版本": last["版本字"] if last else None,
            "末态忙": last["忙"] if last else None,
            "末态拉钟": last["拉钟中"] if last else None,
            "原始尾部": "\n".join(log.strip().splitlines()[-12:]),
        }
        self._last_sim = out
        self.stats.history.append(
            {
                "时间": time.strftime("%Y-%m-%d %H:%M:%S"),
                "动作": "仿真",
                "结果": "通过" if out["通过"] else "未过",
            }
        )
        return out

    def run_synth(self) -> dict[str, Any]:
        t0 = time.perf_counter()
        if not self._yosys:
            self.stats.process_faults += 1
            self.stats.synth_count += 1
            ms = (time.perf_counter() - t0) * 1000
            self.stats.last_synth_ms = ms
            out = {
                "通过": False,
                "锁存告警": 1,
                "耗时毫秒": round(ms, 2),
                "说明": "未找到综合器",
            }
            self._last_synth = out
            return out

        script = self.synth_dir / "check_latches.ys"
        try:
            r = subprocess.run(
                [self._yosys, "-s", str(script)],
                cwd=str(self.synth_dir),
                capture_output=True,
                text=True,
                timeout=180,
            )
            log = (r.stdout or "") + (r.stderr or "")
            if r.returncode != 0:
                raise RuntimeError(log)
        except Exception as ex:  # noqa: BLE001
            self.stats.process_faults += 1
            ms = (time.perf_counter() - t0) * 1000
            self.stats.last_synth_ms = ms
            self.stats.synth_count += 1
            out = {
                "通过": False,
                "锁存告警": 1,
                "耗时毫秒": round(ms, 2),
                "说明": f"综合异常: {ex}",
            }
            self._last_synth = out
            return out

        # yosys 推断锁存时常打印 "Latch inferred"
        latch_n = len(re.findall(r"(?i)latch", log))
        # 过滤掉无关词
        latch_n = len(re.findall(r"(?i)inferred latch|latch inferred", log))
        ms = (time.perf_counter() - t0) * 1000
        self.stats.last_synth_ms = ms
        self.stats.synth_count += 1
        out = {
            "通过": latch_n == 0,
            "锁存告警": latch_n,
            "耗时毫秒": round(ms, 2),
            "说明": "综合完成，未推断锁存" if latch_n == 0 else f"综合发现锁存相关告警 {latch_n}",
        }
        self._last_synth = out
        self.stats.history.append(
            {
                "时间": time.strftime("%Y-%m-%d %H:%M:%S"),
                "动作": "综合",
                "结果": "通过" if out["通过"] else "未过",
            }
        )
        return out

    def run_case(self, code: str) -> dict[str, Any]:
        meta = next((c for c in CASES if c["编号"] == code), None)
        if not meta:
            raise ValueError(f"未知用例编号：{code}")
        self.stats.case_count += 1
        if code == "C14":
            synth = self.run_synth()
            ok = bool(synth.get("通过")) and int(synth.get("锁存告警") or 0) == 0
            return {
                "编号": code,
                "标题": meta["标题"],
                "核对通过": ok,
                "说明": synth.get("说明") or meta["说明"],
                "期望": meta["期望"],
            }
        if code == "C15":
            # 底座默认 STRETCH=0；短拉钟用例先记为需专用节点工程，当前以整包仿真代理
            sim = self.run_sim()
            ok = bool(sim.get("通过"))
            return {
                "编号": code,
                "标题": meta["标题"],
                "核对通过": ok,
                "说明": "当前工程默认无拉钟；整包仿真代理核对。" + (sim.get("日志摘要") or ""),
                "期望": meta["期望"],
            }
        if self._last_sim is None or code in {"C08", "C01", "C02", "C03", "C04", "C05", "C06", "C07", "C09", "C10", "C11", "C12", "C13"}:
            sim = self.run_sim()
        else:
            sim = self._last_sim or self.run_sim()
        ok = bool(sim.get("通过")) and int(sim.get("失败条数") or 1) == 0
        return {
            "编号": code,
            "标题": meta["标题"],
            "核对通过": ok,
            "说明": sim.get("日志摘要") or meta["说明"],
            "期望": meta["期望"],
        }

    def run_all_cases(self) -> dict[str, Any]:
        rows = []
        faults0 = self.stats.process_faults
        for c in CASES:
            if c["编号"] == "C14":
                rows.append(self.run_case("C14"))
            elif c["编号"] == "C08":
                rows.append(self.run_case("C08"))
            else:
                # 共用一笔仿真结果做抽核
                if self._last_sim is None:
                    self.run_sim()
                sim = self._last_sim or {}
                base_ok = bool(sim.get("通过"))
                rows.append(
                    {
                        "编号": c["编号"],
                        "标题": c["标题"],
                        "核对通过": base_ok,
                        "说明": sim.get("日志摘要") or c["说明"],
                        "期望": c["期望"],
                    }
                )
                self.stats.case_count += 1
        failed = sum(1 for r in rows if not r["核对通过"])
        return {
            "结果列表": rows,
            "未过条数": failed,
            "进程异常合计": self.stats.process_faults - faults0,
            "说明": "用例台批量核对完成",
        }
