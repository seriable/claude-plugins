# codex-lead 项目说明（插件仓库）

## 设计依据
- 设计文档：docs/design.md
- 测试命名前缀：CL-Txx（tests/ 下的 bash 测试）
- 实现笔记：docs/notes.md，编号 N-001 起

## 给 Codex 的规则
- 脚本是 bash 入口加 Python 实现（`lock.py`、`state.py`、`ops/*.py`，Python 3.7+，只用标准库），要能在 Windows Git Bash、macOS、Linux 上运行；不依赖 GNU 专有参数（例如 `sed -i` 的写法要两边兼容，或改用 python）。
- 路径可能含中文和空格，所有变量加引号。
- 测试在系统临时目录里建临时 git 仓库，不碰真实项目；不调用真实的 codex 或模型，用假的 `codex` 可执行文件（放在 PATH 前面）模拟。
- 不改 `commands/`、`agents/`、`skills/workflow/SKILL.md`、`skills/workflow/templates/`（主控负责）。

## 主控的规则
- 提交身份：local <local@localhost>。
