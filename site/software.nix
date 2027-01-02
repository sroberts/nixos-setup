# What this repo installs on a host, for the site's software pages, read from
# the evaluated config rather than kept by hand. Only names, versions and
# meta are read, so nothing here builds a package.
#
# System packages, programs and services count only when a file in this repo
# declares or enables them; NixOS's own defaults are left out. Home packages
# are everything in the user's home.packages.
{
  lib,
  host,
  src,
  user ? "sroberts",
  ownPackages ? { },
}:
let
  c = host.config;
  o = host.options;
  hm = c.home-manager.users.${user};
  root = toString src;

  clean = s: builtins.unsafeDiscardStringContext (toString s);
  rel =
    file:
    let
      f = clean file;
    in
    if lib.hasPrefix "${root}/" f then lib.removePrefix "${root}/" f else null;
  safe =
    e:
    let
      r = builtins.tryEval e;
    in
    if r.success then r.value else null;

  info = p: {
    name = clean (p.pname or (builtins.parseDrvName p.name).name);
    version = clean (p.version or "");
    description = clean (p.meta.description or "");
    homepage =
      let
        h = p.meta.homepage or "";
      in
      clean (if builtins.isList h then (if h == [ ] then "" else builtins.head h) else h);
  };

  # First repo file among an option's definitions, or null.
  repoFile = defs: lib.findFirst (f: f != null) null (map (d: rel d.file) defs);

  # Names under `set` whose `.enable = true` is defined in a repo file.
  enabledHere =
    opts:
    builtins.filter (
      n:
      let
        defs = safe (opts.${n}.enable.definitionsWithLocations or [ ]);
      in
      defs != null && builtins.any (d: rel d.file != null && d.value == true) defs
    ) (builtins.attrNames opts);

  systemPackages = lib.concatMap (
    d:
    let
      file = rel d.file;
    in
    lib.optionals (file != null) (map (p: info p // { inherit file; }) d.value)
  ) o.environment.systemPackages.definitionsWithLocations;

  programs = lib.concatMap (
    n:
    let
      pkg = safe (c.programs.${n}.package or null);
    in
    lib.optional (lib.isDerivation pkg) (
      info pkg // { file = repoFile o.programs.${n}.enable.definitionsWithLocations; }
    )
  ) (enabledHere o.programs);

  services = map (
    n:
    let
      opt = o.services.${n}.enable;
      pkg = safe (c.services.${n}.package or null);
    in
    {
      name = n;
      description = clean (
        lib.removeSuffix "." (lib.removePrefix "Whether to enable " (safe opt.description or ""))
      );
      file = repoFile opt.definitionsWithLocations;
      module = repoFile (map (f: { file = f; }) (opt.declarations or [ ]));
      package = if lib.isDerivation pkg then info pkg else null;
    }
  ) (enabledHere o.services);
in
{
  home = map info hm.home.packages;
  system = systemPackages ++ programs;
  inherit services;
  scripts = lib.mapAttrsToList (_: info) (hm.my.scripts or { });
  # Keyed by attribute name (pkgs/<name>.nix), which can differ from pname.
  own = lib.mapAttrsToList (name: p: info p // { inherit name; }) ownPackages;
  webapps = lib.mapAttrsToList (_: e: {
    name = clean e.name;
    comment = clean (e.comment or "");
  }) (lib.filterAttrs (k: _: lib.hasPrefix "webapp-" k) hm.xdg.desktopEntries);
}
