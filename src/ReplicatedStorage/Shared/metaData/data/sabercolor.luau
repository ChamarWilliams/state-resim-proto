SaberColorInfo = {
	['Crimson'] = {
		Hue = 0,
		Saturation = 200/255,
		Saturation2 = 255/255,
		
	},
	['Violet'] = {
		Hue = 270/359,
		Saturation = 200/255,
		Saturation2 = 255/255,
		
	},
	['Ember'] = {
		Hue = 12/359,
		Saturation = 180/255,
		Saturation2 = 255/255,

	},
	['Red'] = {
		Hue = 0/359,
		Saturation = 98/255,
		Saturation2 = 170/255,

	},
	['Blue'] = {
		Hue = 220/359,
		Saturation = 152/255,
		Saturation2 = 178/255,

	},
	['Cyan'] = {
		Hue = 190/359,
		Saturation = 98/255,
		Saturation2 = 170/255,

	},
	['Green'] = {
		Hue = 116/359,
		Saturation = 98/255,
		Saturation2 = 170/255,

	},
	['Olive'] = {
		Hue = 80/359,
		Saturation = 98/255,
		Saturation2 = 200/255,

	},
	['Yellow'] = {
		Hue = 45/359,
		Saturation = 98/255,
		Saturation2 = 170/255,

	},
	['Orange'] = {
		Hue = 20/359,
		Saturation = 115/255,
		Saturation2 = 185/255,

	},
	
	['Purple'] = {
		Hue = 254/359,
		Saturation = 98/255,
		Saturation2 = 170/255,

	},
	['Pink'] = {
		Hue = 341/359,
		Saturation = 98/255,
		Saturation2 = 170/255,

	},
	['White'] = {
		Hue = 212/359,
		Saturation = 0/255,
		Saturation2 = 0/255,

	},
}

function SaberColorInfo.SetSaberColorData(cosmeticsTable, colorName)
	local colorMeta = SaberColorInfo[colorName]
	if not colorMeta then return false end
	cosmeticsTable.SaberColor = cosmeticsTable.SaberColor or {}
	cosmeticsTable.SaberColor.Color = colorName
	cosmeticsTable.SaberColor.HSV = {
		Hue = colorMeta.Hue,
		Saturation = colorMeta.Saturation,
		Saturation2 = colorMeta.Saturation2
	}
	return true
end

return SaberColorInfo
