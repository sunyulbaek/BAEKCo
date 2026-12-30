-- BAEKCo: Keynote 의 현재 슬라이드·발표자 노트를 읽는다.
property US : character id 31
property RS : character id 30
on titleOf(d, i)
	tell application id "com.apple.Keynote"
		try
			return (object text of default title item of slide i of d) as text
		end try
		return ""
	end tell
end titleOf
on notesOf(d, i)
	tell application id "com.apple.Keynote"
		try
			return (presenter notes of slide i of d) as text
		end try
		return ""
	end tell
end notesOf
on run argv
	set lastOut to ""
	repeat
		set out to "closed"
		if application id "com.apple.Keynote" is running then
			try
				tell application id "com.apple.Keynote"
					if (count of documents) is 0 then
						set out to "none"
					else
						set d to front document
						set live to playing
						set i to slide number of current slide of d
						set c to count of slides of d
						set nm to name of d
					end if
				end tell
				if out is not "none" then
					set out to "ok" & US & live & US & nm & US & i & US & c & US & my titleOf(d, i) & US & my notesOf(d, i)
					if i < c then
						set out to out & US & my titleOf(d, i + 1) & US & my notesOf(d, i + 1)
					else
						set out to out & US & "" & US & ""
					end if
				end if
			on error m number e
				if e is -1743 then
					set out to "denied"
				else
					set out to "none"
				end if
			end try
		end if
		if out is not lastOut then
			log out & RS
			set lastOut to out
		end if
		delay 0.4
	end repeat
end run
