## Tools

Tooling is managed via `nix` and `uv`. You may install native dependencies by editing `flake.nix`, or Python packages in `pyproject.toml` or by invoking `uv`.

The environment is managed via `direnv`. Prefix commands via `direnv exec .` in order to access any tools that are installed through those paths.
