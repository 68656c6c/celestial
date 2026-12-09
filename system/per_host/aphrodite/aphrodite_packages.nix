{
  pkgs,
  ...
}:

{
  environment.systemPackages = with pkgs; [
    openmw
  ];
}
