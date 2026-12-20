{ ... }:

{
  services.pipewire = {
    # The ALC255 has two DACs, so the speaker pins come out as a 4.0 device in
    # which ALSA's front pair is the subwoofer (0x14) and the rear pair the
    # speakers (0x1b). Start on the 4.0 + microphone profile instead of
    # WirePlumber's stereo duplex pick, and relabel the channels so stereo
    # lands on the speakers.
    wireplumber.extraConfig."51-ganymedes-audio-profile"."monitor.alsa.rules" = [
      {
        matches = [ { "device.name" = "alsa_card.pci-0000_00_1f.3"; } ];
        actions."update-props"."device.profile" = "output:analog-surround-40+input:analog-stereo";
      }
      {
        matches = [ { "node.name" = "alsa_output.pci-0000_00_1f.3.analog-surround-40"; } ];
        actions."update-props"."audio.position" = [
          "RL"
          "RR"
          "FL"
          "FR"
        ];
      }
    ];

    # The default upmix only sends an ambience mix to the rear, which would
    # leave the subwoofer near silent; copy the front instead.
    extraConfig = {
      client."51-ganymedes-upmix"."stream.properties"."channelmix.upmix-method" = "simple";
      pipewire-pulse."51-ganymedes-upmix"."stream.properties"."channelmix.upmix-method" = "simple";
    };
  };
}
