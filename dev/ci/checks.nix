{
  # Matrix variants: one job per platform, one matrix entry per check. Each
  # variant has its own changes.paths and is skipped (successfully) when none match.
  first-ci-kit.pipelines.default.jobFactories.checks = {
    mode = "matrix";
    matrixJobName = "checks";
    variantArgs.name = "check";
    fn =
      { check, paths }:
      {
        jobs."checks-${check}" = {
          # The default alpine image has no git, which the GitLab variant guard needs to diff.
          gitlab-ci.image = "nixos/nix";
          branches.default = {
            changes.paths = paths ++ [ "dev/ci/**" ];
            triggers.onPush = true;
            triggers.onMergeRequest = true;
          };
          commands = [ "echo running check ${check}" ];
        };
      };
    applications = [
      {
        check = "tf";
        paths = [ "terraform/**/*.tf" ];
      }
      {
        check = "shell";
        paths = [ "**/*.sh" ];
      }
      {
        check = "docs";
        paths = [
          "docs/**"
          "README.md"
        ];
      }
    ];
  };
}
