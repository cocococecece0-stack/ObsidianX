# SPDX-License-Identifier: GPL-3.0-only
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from compare import samples, metrics


class ReportTests(unittest.TestCase):
    def read(self, text):
        with TemporaryDirectory() as folder:
            path = Path(folder) / "session.csv"
            path.write_text("seconds,fps,cpu_percent,thermal,memory_warning" + text, encoding="utf8")
            return samples(path)

    def test_legacy(self):
        data = self.read("\n1,0,200,0,1\n2,48,180,1,0\n3,40,160,2,0\n")
        result = metrics(data, 2, 3)
        self.assertEqual(result["FPS, среднее"], 44)
        self.assertEqual(result["Предупреждений памяти"], 0)
        self.assertEqual(result["Кадров >33 мс"], "—")
        self.assertEqual(result["Первый сильный нагрев в интервале, секунда с запуска"], 3)

    def test_stalls(self):
        data = self.read(",slow_33ms,stalls_100ms,longest_ms\n1,60,100,1,0,0,0,17\n2,0,120,2,1,2,1,206\n")
        result = metrics(data, 1, 2)
        self.assertEqual(result["FPS, среднее"], 30)
        self.assertEqual(result["Из них ≥100 мс"], 1)
        self.assertEqual(result["Макс. интервал, мс"], 206)

    def test_invalid_data(self):
        for rows in ("\n", "\n1,nan,100,0,0", "\n2,10,30,1,0\n1,10,30,1,0"):
            with self.assertRaises(ValueError):
                self.read(rows)


if __name__ == "__main__":
    unittest.main()
