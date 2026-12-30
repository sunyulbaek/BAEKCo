-- BAEKCo: PowerPoint 의 현재 슬라이드·대본을 계속 읽어 stderr(log)로 내보낸다. 문서는 바꾸지 않는다.
-- 형식: 필드 = US(31), 레코드 끝 = RS(30)
property US : character id 31
property RS : character id 30

on notesOf(p, i)
	tell application "Microsoft PowerPoint"
		try
			set sl to slide i of p
			repeat with s in (get shapes of notes page of sl)
				try
					if (placeholder type of placeholder format of s) is placeholder type body placeholder then return (content of text range of text frame of s) as text
				end try
			end repeat
		end try
		return ""
	end tell
end notesOf

on titleOf(p, i)
	tell application "Microsoft PowerPoint"
		try
			repeat with s in (get shapes of slide i of p)
				try
					if has text frame of s then
						set t to (content of text range of text frame of s) as text
						if t is not "" then return t
					end if
				end try
			end repeat
		end try
		return ""
	end tell
end titleOf

on run argv
	set lastKey to ""
	set n to 0
	set lastOut to ""
	repeat
		set out to ""
		if application "Microsoft PowerPoint" is running then
			try
				tell application "Microsoft PowerPoint"
					set live to (count of slide show windows) > 0
					if live then
						set w to slide show window 1
						set p to presentation of w
						set i to 0
						try
							set i to slide index of slide of slideshow view of w
						end try
						if i is 0 then set i to current show position of slideshow view of w
					else if (count of presentations) > 0 then
						set p to active presentation
						set i to 1
						try
							set i to slide index of slide of view of active window
						end try
					else
						set p to missing value
					end if
				end tell
				if p is missing value then
					set out to "none"
				else
					tell application "Microsoft PowerPoint"
						set nm to name of p
						set c to count of slides of p
					end tell
					set k to nm & "|" & i & "|" & c & "|" & live
					-- 장이 바뀌면 바로, 그대로면 3초마다 대본 수정 여부 확인
					if k is not lastKey or n > 9 then
						set out to "ok" & US & live & US & nm & US & i & US & c & US & my titleOf(p, i) & US & my notesOf(p, i)
						if i < c then
							set out to out & US & my titleOf(p, i + 1) & US & my notesOf(p, i + 1)
						else
							set out to out & US & "" & US & ""
						end if
						set lastKey to k
						set n to 0
					end if
					set n to n + 1
				end if
			on error m number e
				if e is -1743 then
					set out to "denied"
				else
					set out to "none"
				end if
			end try
		else
			set out to "closed"
		end if
		if out is not "" and out is not lastOut then
			log out & RS
			set lastOut to out
			if out does not start with "ok" then set lastKey to ""
		end if
		delay 0.3
	end repeat
end run
