# The online server, and nothing else of the game. See "Online server" in README.md.

FROM debian:trixie-slim AS download
RUN apt-get update && apt-get install -y --no-install-recommends unzip
# The checksum is the one Godot publishes with the release.
ADD --checksum=sha256:c7ff14fd28472c8d4f193043de30278dcf7e5241a1dcf7566b02e27addaa33ba \
	https://github.com/godotengine/godot/releases/download/4.7.1-stable/Godot_v4.7.1-stable_linux.x86_64.zip \
	/godot.zip
RUN unzip -p /godot.zip Godot_v4.7.1-stable_linux.x86_64 > /godot && chmod 755 /godot

FROM debian:trixie-slim
COPY --from=download /godot /usr/local/bin/godot
RUN useradd --create-home player && mkdir /server && chown player /server
USER player
WORKDIR /server
# Its own small project file: the game's needs pictures and translations.
RUN printf 'config_version=5\n[application]\nconfig/name="Online server"\n' > project.godot
COPY --chown=player scenes/server.tscn scenes/
COPY --chown=player scripts/ scripts/
# Godot finds the scripts through a list that this makes. Then a short trial, so a
# server that cannot start is noticed here and never replaces the running one.
RUN godot --headless --import && godot --headless --quit-after 30 res://scenes/server.tscn \
	-- --port=8080 2>&1 | tee /tmp/trial && grep -q "listening" /tmp/trial && ! grep -q "SCRIPT ERROR" /tmp/trial
EXPOSE 8080
CMD ["godot", "--headless", "res://scenes/server.tscn", "--", "--port=8080", "--address-header=fly-client-ip"]
