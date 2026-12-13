import http.client
import json
import os
import re
import subprocess
import tempfile
import threading
import unittest
from pathlib import Path
from unittest import mock

import gui.build_html as build_html
import gui.server as server


class BuildHtmlTests(unittest.TestCase):
    def test_pcm_csv_normalization_and_discovery(self):
        with tempfile.TemporaryDirectory() as tmp:
            out_root = Path(tmp)
            pcm_dir = out_root / "pcm_comparison"
            pcm_dir.mkdir(parents=True)
            csv_path = pcm_dir / "pcm_2x2_vs_benchmark_summary.csv"
            csv_path.write_text(
                "method,formulation,horizon_policy,status,total_cost,cost_error_pct,runtime_s,speedup_vs_bench\n"
                "benchmark,standard,full_horizon,OPTIMAL,822426.09,0.0,14.52,1.0\n"
                "standard,standard,fixed_horizon,OPTIMAL,837300.88,1.81,0.47,31.19\n"
                "clustered,clustered,fixed_horizon,OPTIMAL,837300.88,1.81,2.48,5.85\n"
                "clustered_overlap,clustered,adaptive_overlap,OPTIMAL,910000.0,10.65,4.12,3.52\n",
                encoding="utf-8",
            )

            datasets = build_html.load_pcm_benchmarks(out_root)
            self.assertIn("pcm_comparison", datasets)
            rows = datasets["pcm_comparison"]["rows"]
            self.assertEqual(len(rows), 4)
            by_method = {r["method"]: r for r in rows}
            self.assertIn("benchmark", by_method)
            self.assertIn("clustered_pcm", by_method)
            self.assertIn("clustered_adaptive_overlap", by_method)
            self.assertEqual(by_method["standard"]["status"], "OK")
            self.assertEqual(by_method["standard"]["success_rate"], 100.0)
            self.assertAlmostEqual(by_method["standard"]["solve_time_s"], 0.47)
            self.assertAlmostEqual(by_method["standard"]["speedup"], 31.19)
            self.assertAlmostEqual(by_method["standard"]["cost_delta_pct"], 1.81)

    def test_md_to_html_closes_fences_and_sanitizes_links(self):
        md = (
            "# Report\n"
            "| Algo | Gap |\n"
            "| --- | --- |\n"
            "| CCG | 0.001 |\n\n"
            "See [docs](https://example.com/a) and [xss](javascript:alert(1)).\n"
            "```\n"
            "unclosed <script> block"
        )
        rendered = build_html.md_to_html(md)
        self.assertIn("</tr></thead>", rendered)
        self.assertIn('href="https://example.com/a"', rendered)
        self.assertNotIn("javascript:", rendered)
        self.assertTrue(rendered.endswith("</code></pre>"))
        self.assertNotIn("<script>", rendered)

    def test_main_respects_env_and_escapes_script_breakout(self):
        with tempfile.TemporaryDirectory() as tmp:
            tmp_out = Path(tmp) / "output"
            tmp_out.mkdir()
            (tmp_out / "schedule_commitment_result.txt").write_text(
                "evil </script><!-- breakout -->\n", encoding="utf-8"
            )
            detail_dir = tmp_out / "details_schedule_results"
            detail_dir.mkdir()
            (detail_dir / "res_thermalunits.csv").write_text(
                "value\n\n12.5\n25.0\n\n", encoding="utf-8"
            )

            tmp_gui_index = Path(tmp) / "index.html"
            with mock.patch.dict(os.environ, {"MODULE_UC_OUTPUT_DIR": str(tmp_out)}):
                orig_gui = build_html.GUI
                temp_gui = Path(tmp) / "gui"
                temp_gui.mkdir()
                (temp_gui / "assets").symlink_to(orig_gui / "assets")
                build_html.GUI = temp_gui
                try:
                    build_html.main()
                    tmp_gui_index = temp_gui / "index.html"
                    html_text = tmp_gui_index.read_text(encoding="utf-8")
                finally:
                    build_html.GUI = orig_gui

            self.assertEqual(html_text.count("</script>"), 2)  # plotly + app bundle
            self.assertIn("\\u003c/script>", html_text)
            self.assertNotIn("<!-- breakout", html_text)
            m = re.search(r"const DATA = (\{.*?\});\n", html_text)
            self.assertIsNotNone(m)
            embedded = json.loads(m.group(1))
            self.assertEqual(embedded["details"]["res_thermalunits"], [12.5, 25.0])

    def test_dataless_files_skipped_without_opening(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "evicted.csv"
            p.write_text("a,b\n1,2\n", encoding="utf-8")

            fake_stat = mock.Mock()
            fake_stat.st_flags = build_html.SF_DATALESS
            with mock.patch("gui.build_html.os.lstat", return_value=fake_stat):
                with mock.patch("builtins.open", side_effect=AssertionError("open() must not be called on dataless file")):
                    self.assertEqual(build_html.read_csv(p), [])
                    self.assertEqual(build_html.read_txt(p), "")

    def test_head_requests_cannot_escape_gui_jail(self):
        httpd = server.ThreadingHTTPServer(("127.0.0.1", 0), server.Handler)
        port = httpd.server_address[1]
        t = threading.Thread(target=httpd.serve_forever, daemon=True)
        t.start()
        try:
            conn = http.client.HTTPConnection("127.0.0.1", port, timeout=5)
            conn.request("HEAD", "/config/runtime_config.toml")
            resp = conn.getresponse()
            resp.read()
            self.assertEqual(resp.status, 404)
            conn.close()
        finally:
            httpd.shutdown()
            httpd.server_close()


if __name__ == "__main__":
    unittest.main()
