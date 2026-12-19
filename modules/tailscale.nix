# Tailnet between my workstations (nixos-work -> nixos-home SSH, later Nix remote builds).
# Join once per host: `sudo tailscale up --accept-dns=false`, then disable key expiry
# for the machine in the Tailscale admin console.
{ ... }:
{
  services.tailscale = {
    enable = true;
    # UDP 41641, for direct connections instead of DERP relays.
    openFirewall = true;
    # No MagicDNS: NetworkManager keeps /etc/resolv.conf (no systemd-resolved here).
    extraSetFlags = [ "--accept-dns=false" ];
  };
}
