{
  config,
  lib,
  ...
}:

let
  cfg = config.host.cameraStream;
in

{
  options.host.cameraStream.enable = lib.mkEnableOption "the camera-stream user service: webcam and default microphone as an SRT listener on UDP port 9000 for OBS on another machine, started from the sway waybar camera button";

  config = lib.mkIf cfg.enable {
    networking.firewall.allowedUDPPorts = [ 9000 ];

    home-manager.users.artesia =
      { lib, pkgs, ... }:
      let
        # Webcam and default microphone as an SRT listener for OBS elsewhere:
        # Media Source, "local file" off, input srt://<host>:9000?mode=caller.
        # The microphone is whatever PipeWire has as default source, so plugging
        # one in and picking it in pwvucontrol is enough. ffmpeg exits when the
        # caller leaves; the unit restarts it and waits for the next one.
        cameraStream = pkgs.writeShellApplication {
          name = "camera-stream";
          runtimeInputs = [ pkgs.ffmpeg ];
          text = ''
            # An external webcam wins over the built-in one, whose module drops
            # off the USB bus as soon as it starts streaming.
            dev="''${CAMERA_DEVICE:-}"
            if [ -z "$dev" ]; then
              for d in /dev/v4l/by-id/*-video-index0; do
                [ -e "$d" ] || continue
                case "$d" in *Integrated*) continue ;; esac
                dev="$d"
                break
              done
            fi
            dev="''${dev:-/dev/video0}"
            echo "camera: $dev"
            exec ffmpeg -hide_banner -loglevel warning \
              -f v4l2 -input_format mjpeg -video_size 1280x720 -framerate 30 -i "$dev" \
              -f pulse -i default \
              -c:v libx264 -preset ultrafast -tune zerolatency -pix_fmt yuv420p -g 60 \
              -b:v 3M -maxrate 3M -bufsize 6M \
              -c:a aac -b:a 128k -ar 48000 \
              -f mpegts "srt://0.0.0.0:9000?mode=listener&latency=200000&pkt_size=1316"
          '';
        };
      in
      {
        home.packages = [ cameraStream ];
        # Off until started from the waybar camera button
        systemd.user.services.camera-stream = {
          Unit = {
            Description = "Webcam and microphone over SRT";
            # keep retrying: a camera that is slow to appear must not kill the toggle
            StartLimitIntervalSec = 0;
          };
          Service = {
            ExecStart = lib.getExe cameraStream;
            Restart = "always";
            RestartSec = 3;
          };
        };
      };
  };
}
