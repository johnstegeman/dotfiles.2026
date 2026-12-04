function br
  if not using brew
    echo "Error: brew is not installed" >&2
    return 1
  end

  switch $argv[1]
    case up
      brew update; brew upgrade; brew cleanup; brew doctor
    case in
      # Package declarations live in mise's [bootstrap.packages], split by topic under
      # ~/.config/mise/conf.d/ (macOS-only ones in config.macos.toml); this installs
      # whatever is declared but missing.
      mise bootstrap packages apply
    case '*'
      brew $argv
  end
end
