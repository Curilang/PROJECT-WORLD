local t = Def.ActorFrame{}

-- DDR timing (see Scripts/00 ArcadeTiming.lua): set again here in case something changed it, and per player
ArcadeTiming.Apply()
ArcadeTiming.ApplyPerPlayer()

for pn in ivalues(GAMESTATE:GetHumanPlayers()) do
	t[#t+1] = LoadActor("FullCombo", pn)
end

-- CONSTANT arrow visibility (see Scripts/08 ConstantVisibility.lua): keeps the Sudden line at the
-- distance that matches the chosen display time.
for pn in ivalues(GAMESTATE:GetHumanPlayers()) do
	local constant = ConstantVis.Actor(pn)
	if constant then t[#t+1] = constant end
end

-- FLARE gauge (see Scripts/08 FlareGauge.lua): tracks the gauge from the judgments and mirrors it onto the
-- engine's life meter so the song fails exactly when the FLARE is lost.
for pn in ivalues(GAMESTATE:GetHumanPlayers()) do
	if FlareGauge.Init(pn) then
		t[#t+1] = Def.Actor{
			OnCommand=function(self) self:queuecommand("Sync") end,
			JudgmentMessageCommand=function(self, param)
				if param.Player ~= pn then return end
				if FlareGauge.Judge(pn, param.TapNoteScore, param.HoldNoteScore) then
					self:playcommand("Apply")
				end
			end,
			ApplyCommand=function(self)
				local screen = SCREENMAN:GetTopScreen()
				local st = FlareGauge.State[pn]
				if not (screen and screen.GetLifeMeter and st) then return end
				-- SetLife lives on the Player actor (not on the LifeMeter) and moves the engine's bar.
				local player = screen:GetChild("Player" .. ToEnumShortString(pn))
				local lm = screen:GetLifeMeter(pn)
				-- The engine takes up to 8% off for a Miss or NG before we can correct it, so a bar close to
				-- zero would end the song on its own. The engine's bar therefore never goes below 9%
				-- (0.09 + 0.91 * gauge) and only empties when the FLARE is really lost.
				local target = st.failed and 0 or (0.09 + 0.91 * st.gauge)
				if player and player.SetLife and math.abs(lm:GetLife() - target) > 0.0005 then
					player:SetLife(target)
				end
			end,
			-- The engine raises life on every hit, so the value is corrected every frame.
			SyncCommand=function(self)
				self:playcommand("Apply")
				self:sleep(1/60):queuecommand("Sync")
			end,
		}
	end
end

-- "Send Notes Ended" guard (debug menu): the engine saves the high score (grade, PFC/MFC mark...) of a song that was
-- ended early as if it had been played. While the song runs, SAVE SCORES is forced OFF at the stage/song/current levels
-- (the player's choice in ModsLevel_Preferred is never touched). It goes back to ON as soon as every player has had all
-- the rows of the chart judged, or has failed, so a normal clear and a normal fail are saved as usual.
if not GAMESTATE:IsCourseMode() then
	local levels = { "ModsLevel_Stage", "ModsLevel_Song", "ModsLevel_Current" }
	local function SetSave(v)
		for _, lvl in ipairs(levels) do
			local so = GAMESTATE:GetSongOptionsObject(lvl)
			if so then pcall(function() so:SaveScore(v) end) end
		end
	end
	local function AllDone()
		local ss = STATSMAN:GetCurStageStats()
		if not ss then return true end
		for pn in ivalues(GAMESTATE:GetHumanPlayers()) do
			local pss = ss:GetPlayerStageStats(pn)
			if pss and not pss:GetFailed() and not FlareGauge.SongCompleted(pn, true) then return false end
		end
		return true
	end
	local armed = false
	t[#t+1] = Def.Actor{
		OnCommand=function(self)
			armed = false
			if GAMESTATE:IsDemonstration() then return end
			local so = GAMESTATE:GetSongOptionsObject("ModsLevel_Preferred")
			local ok, v = pcall(function() return so:SaveScore() end)
			if ok and v == false then return end   -- the player already chose not to save
			armed = true
			SetSave(false)
			self:queuecommand("Check")
		end,
		CheckCommand=function(self)
			if not armed then return end
			if AllDone() then
				armed = false
				SetSave(true)
				return
			end
			self:sleep(0.05):queuecommand("Check")
		end,
	}
end

return t
