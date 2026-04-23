.PHONY: all build clean install uninstall

PREFIX ?= $(HOME)/.local
BINDIR ?= $(PREFIX)/bin

BINS := window-ocr ai-auto-continue-menu
SCRIPTS := ai-auto-continue.sh ai-auto-continue.command ai-cooldown-detect.py
LAUNCHERS := launch-claude-desktop.command launch-menu-bar.command

all: build

build: $(BINS)

window-ocr: window_ocr.swift
	/usr/bin/swiftc $< -o $@

ai-auto-continue-menu: ai-auto-continue-menu.swift
	/usr/bin/swiftc $< -o $@

clean:
	rm -f $(BINS)

install: build
	@echo "Installing to $(BINDIR) ..."
	@mkdir -p $(BINDIR)
	@cp $(SCRIPTS) $(BINS) $(LAUNCHERS) $(BINDIR)/
	@chmod +x $(addprefix $(BINDIR)/,$(notdir $(SCRIPTS) $(BINS) $(LAUNCHERS)))
	@echo "Done. Make sure $(BINDIR) is in your PATH."

uninstall:
	@echo "Removing from $(BINDIR) ..."
	@rm -f $(addprefix $(BINDIR)/,$(notdir $(SCRIPTS) $(BINS) $(LAUNCHERS)))
	@echo "Done."
