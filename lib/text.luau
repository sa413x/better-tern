--!strict
-- A message in Tern's language. Tern lays out right-to-left languages from left to right too, so their
-- text is marked (as a right-to-left isolate) to keep its words in order around names and commands.
return function(key: string, args: any): string
	local text = tern.i18n.t(key, args)
	return if tern.i18n.dir() == "rtl" then "\u{2067}" .. text .. "\u{2069}" else text
end
