--[[
    Name: weapon_cosmetics_view_improved
    Author: Alfthebigheaded
]]
local mod = get_mod("weapon_cosmetics_view_improved")
local CCVI = get_mod("character_cosmetics_view_improved")
local weapon_customization = get_mod("weapon_customization")

local ItemUtils = require("scripts/utilities/items")
local ItemPassTemplates = require("scripts/ui/pass_templates/item_pass_templates")
local UIFontSettings = require("scripts/managers/ui/ui_font_settings")
local ColorUtilities = require("scripts/utilities/ui/colors")
local StoreView = require("scripts/ui/views/store_view/store_view")
local Breeds = require("scripts/settings/breed/breeds")

local InventoryWeaponCosmeticsView =
	require("scripts/ui/views/inventory_weapon_cosmetics_view/inventory_weapon_cosmetics_view")
local InventoryView = require("scripts/ui/views/inventory_view/inventory_view")
local ButtonPassTemplates = require("scripts/ui/pass_templates/button_pass_templates")
local MasterItems = require("scripts/backend/master_items")
local UISettings = require("scripts/settings/ui/ui_settings")
local UISoundEvents = require("scripts/settings/ui/ui_sound_events")
local UIWidget = require("scripts/managers/ui/ui_widget")
local ViewElementInventoryWeaponPreview =
	require("scripts/ui/view_elements/view_element_inventory_weapon_preview/view_element_inventory_weapon_preview")
local Promise = require("scripts/foundation/utilities/promise")
local PENANCE_TRACK_ID = "dec942ce-b6ba-439c-95e2-022c5d71394d"
local ProfileUtils = require("scripts/utilities/profile_utils")

local CosmeticsInspectView = require("scripts/ui/views/cosmetics_inspect_view/cosmetics_inspect_view")

local base_item
current_commodores_offers = {}

mod.grab_current_commodores_items = function(self, archetype)
	local player = Managers.player and Managers.player:local_player(1)
	local archetype_name = player and player:archetype_name() or nil

	-- Resolve archetype storefront
	local storefront = "premium_store_featured"
	if archetype == "veteran" or (archetype == nil and archetype_name == "veteran") then
		storefront = "premium_store_skins_veteran"
	elseif archetype == "zealot" or (archetype == nil and archetype_name == "zealot") then
		storefront = "premium_store_skins_zealot"
	elseif archetype == "psyker" or (archetype == nil and archetype_name == "psyker") then
		storefront = "premium_store_skins_psyker"
	elseif archetype == "ogryn" or (archetype == nil and archetype_name == "ogryn") then
		storefront = "premium_store_skins_ogryn"
	elseif archetype == "adamant" or (archetype == nil and archetype_name == "adamant") then
		storefront = "premium_store_skins_adamant"
	elseif archetype == "broker" or (archetype == nil and archetype_name == "broker") then
		storefront = "premium_store_skins_broker"
	elseif archetype == "cryptic" or (archetype == nil and archetype_name == "cryptic") then
		storefront = "premium_store_skins_cryptic"
	elseif archetype == "dauntless" or (archetype == nil and archetype_name == "dauntless") then
		storefront = "premium_store_skins_dauntless"
	end

	local data_service = Managers.data_service
	local store_service = data_service and data_service.store

	if not store_service or not store_service.get_premium_store then
		return Promise.resolved()
	end

	-- Always include featured storefront as well
	local promises = {}

	local archetype_promise = store_service:get_premium_store(storefront)
	if archetype_promise then
		table.insert(promises, archetype_promise)
	end

	local featured_promise = store_service:get_premium_store("premium_store_featured")
	if featured_promise then
		table.insert(promises, featured_promise)
	end

	if #promises == 0 then
		return Promise.resolved()
	end

	return Promise.all(unpack(promises)):next(function(results)
		-- Merge offers from all results, avoid duplicates by offerId
		local offers_by_id = {}

		for i = 1, #current_commodores_offers do
			local existing_offer = current_commodores_offers[i]
			local existing_offer_id = existing_offer and existing_offer.offerId

			if existing_offer_id then
				offers_by_id[existing_offer_id] = i
			end
		end

		for r = 1, #results do
			local data = results[r]

			if data and data.offers then
				for i = 1, #data.offers do
					local offer = data.offers[i]
					local offer_id = offer and offer.offerId

					if offer_id then
						-- Attach layout_config reference if present on this result
						offer["layout_config"] = data.layout_config

						local existing_index = offers_by_id[offer_id]

						if existing_index then
							current_commodores_offers[existing_index] = offer
						else
							offers_by_id[offer_id] = #current_commodores_offers + 1
							current_commodores_offers[#current_commodores_offers + 1] = offer
						end
					end
				end
			end
		end
	end)
end

mod.get_wishlist = function()
	local CCVI = get_mod("character_cosmetics_view_improved")
	local wishlist = CCVI and CCVI:get("wishlisted_items")

	if wishlist == nil then
		wishlist = mod:get("wishlisted_items")
	end

	wishlisted_items = type(wishlist) == "table" and wishlist or {}
end

mod.set_wishlist = function()
	local CCVI = get_mod("character_cosmetics_view_improved")
	if CCVI then
		mod:set("wishlisted_items", wishlisted_items)
		CCVI:set("wishlisted_items", wishlisted_items)
	else
		mod:set("wishlisted_items", wishlisted_items)
	end
end

mod.is_item_on_wishlist = function(item_name)
	if not item_name or type(wishlisted_items) ~= "table" or table.is_empty(wishlisted_items) then
		return false
	end

	for i = 1, #wishlisted_items do
		local entry = wishlisted_items[i]

		if entry and entry.name == item_name then
			return true
		end
	end

	return false
end

mod.on_all_mods_loaded = function()
	mod.get_wishlist()

	CCVI = get_mod("character_cosmetics_view_improved")

	-- Override weapon_customization function to prevent crash when immediately backing out of store view. (For old version of EWC, keeping in just incase someone is still using it.)
	weapon_customization = get_mod("weapon_customization")

	local vector3 = Vector3
	local vector3_box = Vector3Box
	local vector3_unbox = vector3_box.unbox
	local vector3_is_valid = vector3.is_valid
	local Unit = Unit
	local unit_set_local_position = Unit.set_local_position

	if weapon_customization then
		weapon_customization.set_light_positions = function(self)
			-- Get cosmetic view
			self:get_cosmetic_view()
			local cosmetics_view = self.cosmetics_view

			if self.preview_lights and cosmetics_view then
				for _, unit_data in pairs(self.preview_lights) do
					-- Get default position
					local default_position = unit_data and unit_data.position and vector3_unbox(unit_data.position)

					if default_position and vector3_is_valid(default_position) then
						-- Get difference to link unit position
						local weapon_preview = cosmetics_view._weapon_preview
						local weapon_spawner = weapon_preview and weapon_preview._ui_weapon_spawner
						local link_position = weapon_spawner
							and weapon_spawner._link_unit_position
							and vector3_unbox(weapon_spawner._link_unit_position)
						local base_position = weapon_spawner
							and weapon_spawner._link_unit_base_position
							and vector3_unbox(weapon_spawner._link_unit_base_position)

						if
							link_position
							and base_position
							and vector3_is_valid(link_position)
							and vector3_is_valid(base_position)
						then
							local link_difference = base_position - link_position
							-- Position with offset
							local light_position = vector3(
								default_position[1],
								default_position[2] - link_difference[2],
								default_position[3]
							)

							if unit_data.unit and Unit.alive(unit_data.unit) then
								unit_set_local_position(unit_data.unit, 1, light_position)
							end
						end
					end
				end
			end
		end
	end

	-- same functionality included in ccvi
	if not CCVI then
		mod.wishlist_store_check = function(self, archetype)
			if type(wishlisted_items) == "table" and not table.is_empty(wishlisted_items) then
				return mod.grab_current_commodores_items(self, archetype) or Promise.resolved()
			end

			return Promise.resolved()
		end

		mod.display_wishlist_notification = function(self)
			if mod:get("toggle_wishlist_notifications") == false then
				return
			end

			local _store_promise_ogryn = mod.wishlist_store_check(self, "ogryn")

			if _store_promise_ogryn then
				_store_promise_ogryn:next(function(data)
					local _store_promise_zealot = mod.wishlist_store_check(self, "zealot")

					_store_promise_zealot:next(function(data)
						local _store_promise_veteran = mod.wishlist_store_check(self, "veteran")

						_store_promise_veteran:next(function(data)
							local _store_promise_psyker = mod.wishlist_store_check(self, "psyker")

							_store_promise_psyker:next(function(data)
								local _store_promise = mod.wishlist_store_check(self)

								_store_promise:next(function(data)
									local available_items = {}
									local available_count = 0

									if type(wishlisted_items) == "table" then
										for i = 1, #wishlisted_items do
											local item = wishlisted_items[i]

											if item then
												local item_name = item.name
												local gearid = item.gearid

												if item_name or gearid then
													local purchase_offer =
														mod.get_item_in_current_commodores(self, gearid, item_name)

													if purchase_offer ~= nil then
														local item_text = Localize(item.display_name)

														if item.parent_item then
															item_text = item_text .. " (" .. item.parent_item .. ")"
														end

														available_count = available_count + 1
														available_items[available_count] = item_text
													end
												end
											end
										end
									end

									if available_count > 0 then
										local text = "{#color(255, 170, 30)}"
											.. Localize("loc_VLWC_wishlist_notification")
											.. "\n"
										for i = 1, available_count do
											text = text
												.. "{#color(125, 108, 56)} {#color(169, 191, 153)}"
												.. available_items[i]
												.. "\n"
										end

										if Managers.event then
											Managers.event:trigger("event_add_notification_message", "default", text)
										end
									end
								end)
							end)
						end)
					end)
				end)
			end
		end

		-- display wishlist notifications when going to character select screen...
		mod:hook_safe(CLASS.StateMainMenu, "event_main_menu_entered", function(self, profile)
			mod.display_wishlist_notification(self)
		end)
	end
end

mod.remove_item_from_wishlist = function(item_name)
	if item_name and type(wishlisted_items) == "table" and not table.is_empty(wishlisted_items) then
		for i = #wishlisted_items, 1, -1 do
			local entry = wishlisted_items[i]

			if entry and entry.name == item_name then
				table.remove(wishlisted_items, i)
			end
		end
	end
end

mod.update_wishlist_icons = function(self)
	local item_grid = self._item_grid
	local widgets = item_grid and item_grid:widgets()

	if not widgets then
		return
	end

	-- Checking for matching wishlist entries to determine if item is on wishlist and icon should be shown.
	for i = 1, #widgets do
		local widget = widgets[i]
		local entry = widget and widget.content and widget.content.entry

		if entry then
			local item = entry.real_item and entry.real_item.__master_item
			local item_on_wishlist = false

			if item and (item.item_type == "WEAPON_SKIN" or item.item_type == "WEAPON_TRINKET") then
				item_on_wishlist = mod.is_item_on_wishlist(item.name)
			end

			entry.item_on_wishlist = item_on_wishlist
		end
	end
end

-- When selecting any weapon cosmetic, remove equip button on locked items, set purchase offer and grab all other locked weapon cosmetics if not done already.
mod:hook_safe(CLASS.InventoryWeaponCosmeticsView, "_preview_element", function(self, element)
	-- Test version Extended Weapon Customization Compatability
	if self._context and self._context.customize_attachments then
		return
	end

	local previewed_item = self._previewed_item

	if not previewed_item then
		return
	end

	if self._selected_tab_index == 1 then
		if previewed_item.name and string.find(previewed_item.name, "trinket") then
			if base_item then
				self._previewed_item = base_item
				previewed_item = base_item
			end
		else
			base_item = previewed_item
		end
	end

	-- Update equip, store and wishlist buttons for selected weapon/trinket...
	if element and (self._selected_tab_index == 1 or self._selected_tab_index == 2) then
		local widgets_by_name = self._widgets_by_name

		if not widgets_by_name then
			return
		end

		local show_store_button = false
		local store_button = widgets_by_name.weapon_store_button

		if store_button then
			store_button.content.visible = element.purchase_offer and true or false
			show_store_button = store_button.content.visible
		end

		-- move the item name widget to account for the store button...
		local item_name_widget = widgets_by_name.item_name

		if show_store_button and item_name_widget then
			item_name_widget.offset[2] = item_name_widget.offset[2] - 80
		end

		-- find if item is on wishlist
		local selected_item = previewed_item and previewed_item.__master_item
		local wishlist_button = widgets_by_name.wishlist_button

		if wishlist_button then
			local background_gradient = wishlist_button.style and wishlist_button.style.background_gradient

			if background_gradient then
				local item_on_wishlist = selected_item
					and (selected_item.item_type == "WEAPON_SKIN" or selected_item.item_type == "WEAPON_TRINKET")
					and mod.is_item_on_wishlist(selected_item.name)

				background_gradient.default_color = item_on_wishlist and Color.terminal_text_warning_light(nil, true)
					or Color.terminal_background_gradient(nil, true)
			end
		end

		mod.update_wishlist_icons(self)

		Selected_purchase_offer = element.purchase_offer

		if wishlist_button then
			local master_item = previewed_item and previewed_item.__master_item
			wishlist_button.content.visible = (
				previewed_item
				and previewed_item.__locked == true
				and master_item
				and master_item.source == "premium_store"
			)
				or Selected_purchase_offer ~= nil
				or false
		end

		if weapon_customization then
			if store_button then
				store_button.offset = {
					-65,
					-55,
					0,
				}
			end

			if wishlist_button then
				wishlist_button.offset = {
					-5,
					0,
					0,
				}
			end
		else
			if store_button then
				store_button.offset = {
					-5,
					-70,
					0,
				}
			end

			if wishlist_button then
				-- If store button isnt visible, need to move wishlist button to account for the infopanel position
				wishlist_button.offset = show_store_button and {
					50,
					-22,
					2,
				} or {
					25,
					30,
					2,
				}
			end
		end

		if CCVI then
			CCVI.Selected_purchase_offer = Selected_purchase_offer
		end
	end
end)

mod:hook_safe(CLASS.InventoryView, "on_enter", function(self)
	-- cache available commodores shop items when entering the inventory...
	mod.grab_current_commodores_items(self)
end)

mod:hook_safe(CLASS.InventoryView, "on_exit", function(self)
	-- clear cached commodores offers so they are re-fetched fresh next time and don't grow unbounded...
	current_commodores_offers = {}
end)

mod:hook_require("scripts/ui/pass_templates/item_pass_templates", function(instance)
	instance.item_icon = {}
end)

mod:hook_safe(CLASS.InventoryWeaponCosmeticsView, "on_enter", function(self)
	mod.get_wishlist()

	local time_since_launch = Application.time_since_launch

	-- Updating the default widgets for the grid entries to add custom icons for wishlists, store prices etc...
	local symbol_text_style = table.clone(UIFontSettings.header_3)

	symbol_text_style.text_color = Color.terminal_text_body_sub_header(255, true)
	symbol_text_style.default_color = Color.terminal_text_body_sub_header(255, true)
	symbol_text_style.hover_color = Color.terminal_icon_selected(255, true)
	symbol_text_style.selected_color = Color.terminal_corner_selected(255, true)
	symbol_text_style.font_size = 24
	symbol_text_style.drop_shadow = false

	local item_lock_symbol_text_style = table.clone(symbol_text_style)

	item_lock_symbol_text_style.text_horizontal_alignment = "right"
	item_lock_symbol_text_style.text_vertical_alignment = "bottom"
	item_lock_symbol_text_style.offset = {
		-10,
		-5,
		7,
	}

	local item_owned_text_style = table.clone(UIFontSettings.header_2)

	item_owned_text_style.text_horizontal_alignment = "right"
	item_owned_text_style.text_vertical_alignment = "bottom"
	item_owned_text_style.horizontal_alignment = "right"
	item_owned_text_style.vertical_alignment = "bottom"
	item_owned_text_style.offset = {
		0,
		4,
		15,
	}
	item_owned_text_style.text_color = Color.terminal_text_body(255, true)

	local function item_change_function(content, style)
		local hotspot = content.hotspot

		if not hotspot then
			return
		end

		local is_selected = hotspot.is_selected
		local is_focused = hotspot.is_focused
		local is_hover = hotspot.is_hover
		local default_color = style.default_color
		local selected_color = style.selected_color
		local hover_color = style.hover_color
		local color

		if is_selected or is_focused then
			color = selected_color
		elseif is_hover then
			color = hover_color
		else
			color = default_color
		end

		local progress = math.max(
			math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0),
			hotspot.anim_focus_progress or 0
		)

		ColorUtilities.color_lerp(style.color, color, progress, style.color)
	end

	local function _symbol_text_change_function(content, style)
		local hotspot = content.hotspot

		if not hotspot then
			return
		end

		local is_selected = hotspot.is_selected
		local is_focused = hotspot.is_focused
		local is_hover = hotspot.is_hover
		local default_text_color = style.default_color
		local hover_color = style.hover_color
		local text_color = style.text_color
		local selected_color = style.selected_color
		local color

		if is_selected or is_focused then
			color = selected_color
		elseif is_hover then
			color = hover_color
		else
			color = default_text_color
		end

		local progress = math.max(
			math.max(hotspot.anim_hover_progress or 0, hotspot.anim_select_progress or 0),
			hotspot.anim_focus_progress or 0
		)

		ColorUtilities.color_lerp(text_color, color, progress, text_color)
	end

	local item_store_icon_text_style = table.clone(UIFontSettings.header_3)

	item_store_icon_text_style.text_color = Color.terminal_corner_selected(255, true)
	item_store_icon_text_style.default_color = Color.terminal_corner_selected(255, true)
	item_store_icon_text_style.hover_color = Color.terminal_corner_selected(255, true)
	item_store_icon_text_style.selected_color = Color.terminal_corner_selected(255, true)
	item_store_icon_text_style.font_size = 24
	item_store_icon_text_style.drop_shadow = false
	item_store_icon_text_style.text_horizontal_alignment = "left"
	item_store_icon_text_style.text_vertical_alignment = "bottom"
	item_store_icon_text_style.offset = {
		10,
		0,
		7,
	}

	local wishlist_icon_text_style = table.clone(UIFontSettings.header_3)

	wishlist_icon_text_style.text_color = Color.terminal_corner_selected(255, true)
	wishlist_icon_text_style.default_color = Color.terminal_corner_selected(255, true)
	wishlist_icon_text_style.hover_color = Color.terminal_corner_selected(255, true)
	wishlist_icon_text_style.selected_color = Color.terminal_corner_selected(255, true)
	wishlist_icon_text_style.font_size = 18
	wishlist_icon_text_style.drop_shadow = false
	wishlist_icon_text_style.text_horizontal_alignment = "right"
	wishlist_icon_text_style.text_vertical_alignment = "top"
	wishlist_icon_text_style.offset = {
		-10,
		5,
		7,
	}

	local weapon_icon_size = UISettings.weapon_icon_size
	local item_icon_size = UISettings.item_icon_size

	local item_price_style = table.clone(UIFontSettings.body)

	item_price_style.text_horizontal_alignment = "left"
	item_price_style.text_vertical_alignment = "bottom"
	item_price_style.horizontal_alignment = "left"
	item_price_style.vertical_alignment = "center"
	item_price_style.offset = {
		35,
		-8,
		12,
	}
	item_price_style.font_size = 20
	item_price_style.text_color = Color.white(255, true)
	item_price_style.default_color = Color.white(255, true)
	item_price_style.hover_color = Color.white(255, true)

	local gear_item_price_style = table.clone(item_price_style)

	gear_item_price_style.offset = {
		25,
		-3,
		12,
	}

	-- override the item icon to include wishlist functionality and any other tweaks I want
	ItemPassTemplates.item_icon = {
		{
			content_id = "hotspot",
			pass_type = "hotspot",
			style = {
				on_hover_sound = UISoundEvents.default_mouse_hover,
				on_pressed_sound = UISoundEvents.default_click,
			},
		},
		{
			pass_type = "texture",
			style_id = "outer_shadow",
			value = "content/ui/materials/frames/dropshadow_medium",
			style = {
				horizontal_alignment = "center",
				scale_to_material = true,
				vertical_alignment = "center",
				color = Color.black(200, true),
				size_addition = {
					20,
					20,
				},
			},
		},
		{
			pass_type = "texture_uv",
			style_id = "icon",
			value = "content/ui/materials/icons/items/containers/item_container_landscape",
			value_id = "icon",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "top",
				material_values = {},
				offset = {
					0,
					0,
					4,
				},
				uvs = {
					{
						(weapon_icon_size[1] - item_icon_size[1]) * 0.5 / weapon_icon_size[1],
						(weapon_icon_size[2] - item_icon_size[2]) * 0.5 / weapon_icon_size[2],
					},
					{
						1 - (weapon_icon_size[1] - item_icon_size[1]) * 0.5 / weapon_icon_size[1],
						1 - (weapon_icon_size[2] - item_icon_size[2]) * 0.5 / weapon_icon_size[2],
					},
				},
			},
			visibility_function = function(content, style)
				local use_placeholder_texture = content.use_placeholder_texture

				if use_placeholder_texture and use_placeholder_texture == 0 then
					return true
				end

				return false
			end,
		},
		{
			pass_type = "rotated_texture",
			style_id = "loading",
			value = "content/ui/materials/loading/loading_small",
			style = {
				angle = 0,
				horizontal_alignment = "center",
				vertical_alignment = "center",
				size = {
					80,
					80,
				},
				color = {
					60,
					160,
					160,
					160,
				},
				offset = {
					0,
					0,
					4,
				},
			},
			visibility_function = function(content, style)
				local use_placeholder_texture = content.use_placeholder_texture

				if not use_placeholder_texture or use_placeholder_texture == 1 then
					return true
				end

				return false
			end,
			change_function = function(content, style, _, dt)
				local add = -0.5 * dt

				style.rotation_progress = ((style.rotation_progress or 0) + add) % 1
				style.angle = style.rotation_progress * math.pi * 2
			end,
		},
		{
			pass_type = "texture",
			style_id = "background",
			value = "content/ui/materials/backgrounds/default_square",
			style = {
				color = Color.terminal_background_dark(nil, true),
				selected_color = Color.terminal_background_selected(nil, true),
				offset = {
					0,
					0,
					0,
				},
			},
		},
		{
			pass_type = "texture",
			style_id = "background_gradient",
			value = "content/ui/materials/gradients/gradient_vertical",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				default_color = {
					100,
					33,
					35,
					37,
				},
				color = {
					100,
					33,
					35,
					37,
				},
				offset = {
					0,
					0,
					1,
				},
			},
		},
		{
			pass_type = "texture",
			style_id = "button_gradient",
			value = "content/ui/materials/gradients/gradient_diagonal_down_right",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				default_color = Color.terminal_background_gradient(nil, true),
				selected_color = Color.terminal_frame_selected(nil, true),
				offset = {
					0,
					0,
					1,
				},
			},
			change_function = function(content, style)
				ButtonPassTemplates.terminal_button_change_function(content, style)
				ButtonPassTemplates.terminal_button_hover_change_function(content, style)
			end,
		},
		{
			pass_type = "texture",
			style_id = "frame",
			value = "content/ui/materials/frames/frame_tile_2px",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				color = Color.terminal_frame(nil, true),
				default_color = Color.terminal_frame(nil, true),
				selected_color = Color.terminal_frame_selected(nil, true),
				hover_color = Color.terminal_frame_hover(nil, true),
				offset = {
					0,
					0,
					6,
				},
			},
			change_function = item_change_function,
		},
		{
			pass_type = "texture",
			style_id = "corner",
			value = "content/ui/materials/frames/frame_corner_2px",
			style = {
				horizontal_alignment = "center",
				vertical_alignment = "center",
				color = Color.terminal_corner(nil, true),
				default_color = Color.terminal_corner(nil, true),
				selected_color = Color.terminal_corner_selected(nil, true),
				hover_color = Color.terminal_corner_hover(nil, true),
				offset = {
					0,
					0,
					7,
				},
			},
			change_function = item_change_function,
		},
		{
			pass_type = "texture",
			style_id = "equipped_icon",
			value = "content/ui/materials/icons/items/equipped_label",
			style = {
				horizontal_alignment = "right",
				vertical_alignment = "top",
				size = {
					32,
					32,
				},
				offset = {
					0,
					0,
					8,
				},
			},
			visibility_function = function(content, style)
				return content.equipped
			end,
		},
		{
			pass_type = "text",
			style_id = "owned",
			value = "",
			value_id = "owned",
			style = item_owned_text_style,
			visibility_function = function(content, style)
				return content.owned
			end,
		},
		{
			pass_type = "text",
			value = "",
			style = item_lock_symbol_text_style,
			visibility_function = function(content, style)
				return content.locked
			end,
			change_function = _symbol_text_change_function,
		},
		{
			pass_type = "rect",
			style = {
				vertical_alignment = "bottom",
				offset = {
					0,
					0,
					3,
				},
				color = {
					150,
					0,
					0,
					0,
				},
				size = {
					nil,
					40,
				},
			},
			visibility_function = function(content, style)
				local is_locked = content.locked
				local is_sold = content.has_price_tag and not content.sold

				return is_locked or is_sold
			end,
		},
		{
			pass_type = "text",
			style_id = "price_text",
			value = "n/a",
			value_id = "price_text",
			style = gear_item_price_style,
			visibility_function = function(content, style)
				return content.has_price_tag and not content.sold
			end,
		},
		{
			pass_type = "texture",
			style_id = "wallet_icon",
			value = "content/ui/materials/base/ui_default_base",
			value_id = "wallet_icon",
			style = {
				horizontal_alignment = "left",
				vertical_alignment = "bottom",
				size = {
					28,
					20,
				},
				offset = {
					-2,
					-5,
					12,
				},
				color = {
					255,
					255,
					255,
					255,
				},
			},
			visibility_function = function(content, style)
				return content.has_price_tag and not content.sold
			end,
		},
		{
			pass_type = "texture",
			value = "content/ui/materials/symbols/new_item_indicator",
			style = {
				horizontal_alignment = "right",
				vertical_alignment = "top",
				size = {
					100,
					100,
				},
				offset = {
					30,
					-30,
					5,
				},
				color = Color.terminal_corner_selected(255, true),
			},
			visibility_function = function(content, style)
				local element = content.element

				return element and element.new_item_marker
			end,
			change_function = function(content, style)
				local element = content.element

				if not element then
					return
				end

				local speed = 5
				local anim_progress = 1 - (0.5 + math.sin(time_since_launch() * speed) * 0.5)
				local hotspot = content.hotspot

				style.color[1] = 150 + anim_progress * 80

				if hotspot and (hotspot.is_selected or hotspot.on_hover_exit) then
					element.new_item_marker = nil

					local item = element.real_item or element.item

					if element.remove_new_marker_callback and item then
						element.remove_new_marker_callback(item)
					end
				end
			end,
		},
		{
			pass_type = "texture",
			style_id = "favorite_icon",
			value = "content/ui/materials/symbols/character_level",
			style = {
				horizontal_alignment = "right",
				vertical_alignment = "bottom",
				size = {
					40,
					40,
				},
				offset = {
					0,
					0,
					9,
				},
				color = Color.ui_veteran(255, true),
			},
			visibility_function = function(content, style)
				return content.favorite
			end,
		},
		{
			pass_type = "text",
			value = Utf8.upper(Localize("loc_VLWC_wishlist")),
			style = wishlist_icon_text_style,
			visibility_function = function(content, style)
				if content.entry and content.entry.item_on_wishlist then
					return true
				else
					return false
				end
			end,
			change_function = _symbol_text_change_function,
		},
	}
end)

mod:hook_safe(CLASS.InventoryWeaponCosmeticsView, "on_exit", function(self)
	mod.set_wishlist()

	Selected_purchase_offer = {}
	if CCVI then
		CCVI.Selected_purchase_offer = {}
	end
end)

-- Quick check to see if item is locked... not a full can it be equipped, as that is handled beforehand to set the locked status in the weapon_cosmetics_view code.
mod.can_item_be_equipped = function(self, selected_item)
	return selected_item ~= nil and selected_item.__locked ~= true
end

----------------------------------------------------------------------------------
-- COPIED FROM PENANCES_IMPROVED -------------------------------------------------
----------------------------------------------------------------------------------

local CosmeticsInspectViewSettings = require("scripts/ui/views/cosmetics_inspect_view/cosmetics_inspect_view_settings")
local ItemSlotSettings = require("scripts/settings/item/item_slot_settings")
local UIWorldSpawner = require("scripts/managers/ui/ui_world_spawner")
local WorldRenderUtils = require("scripts/utilities/world_render")
mod:hook_safe(
	UIWorldSpawner,
	"_shading_callback",
	function(self, world, shading_env, viewport, default_shading_environment_name)
		if self._disable_item_preview_dof and shading_env then
			ShadingEnvironment.set_scalar(shading_env, "dof_enabled", 0)
		end
	end
)
local ANIMATION_SLOTS_MAP = {
	slot_animation_emote_1 = true,
	slot_animation_emote_2 = true,
	slot_animation_emote_3 = true,
	slot_animation_emote_4 = true,
	slot_animation_emote_5 = true,
	slot_animation_end_of_round = true,
}

local function _item_preview_camera_id(item)
	local preview_camera = item and item.optional_preview_camera

	if type(preview_camera) == "string" and preview_camera ~= "" then
		return preview_camera
	end
end

CosmeticsInspectView._setup_background_world = function(self)
	local profile = self._preview_profile or self._mannequin_profile
	local archetype = profile and profile.archetype
	local breed_name = archetype and archetype.breed or "human"
	local breed = Breeds[breed_name]
	local body_size = (breed and breed.body_size) or "human_sized"
	local default_camera_event_id = string.format("event_register_%s_cosmetics_preview_default_camera", body_size)

	self[default_camera_event_id] = function(instance, camera_unit)
		if instance._context then
			instance._context.camera_unit = camera_unit
		end

		instance._default_camera_unit = camera_unit

		local viewport_name = CosmeticsInspectViewSettings.viewport_name
		local viewport_type = CosmeticsInspectViewSettings.viewport_type
		local viewport_layer = CosmeticsInspectViewSettings.viewport_layer
		local shading_environment = CosmeticsInspectViewSettings.shading_environment

		if instance._world_spawner then
			instance._world_spawner:create_viewport(
				camera_unit,
				viewport_name,
				viewport_type,
				viewport_layer,
				shading_environment
			)
		end

		instance:_unregister_event(default_camera_event_id)
	end

	self:_register_event(default_camera_event_id)

	self._item_camera_by_slot_id = {}
	self._preview_camera_by_id = {}

	for slot_name, slot in pairs(ItemSlotSettings) do
		local slot_type = slot and slot.slot_type
		local is_gear = slot_type == "gear"
		local is_body = slot_type == "body"
		local is_companion_gear = slot_name == "slot_companion_gear_full"
		local valid_player_slot = is_gear and not is_companion_gear

		valid_player_slot = valid_player_slot or is_body

		if valid_player_slot then
			local item_camera_event_id =
				string.format("event_register_%s_%s_cosmetics_preview_item_camera", body_size, slot_name)

			self[item_camera_event_id] = function(instance, camera_unit)
				instance._item_camera_by_slot_id[slot_name] = camera_unit

				instance:_unregister_event(item_camera_event_id)
			end

			self:_register_event(item_camera_event_id)
		elseif archetype and archetype.companion_breed and is_companion_gear then
			local item_camera_event_id =
				string.format("event_register_%s_%s_cosmetics_preview_item_camera", archetype.name, slot_name)

			self[item_camera_event_id] = function(instance, camera_unit)
				instance._item_camera_by_slot_id[slot_name] = camera_unit

				instance:_unregister_event(item_camera_event_id)
			end

			self:_register_event(item_camera_event_id)
		end
	end

	if MasterItems.has_data() then
		local registered_preview_cameras = {}
		local master_items = MasterItems.get_cached()

		for _, item in pairs(master_items) do
			local camera_id = _item_preview_camera_id(item)

			if camera_id and not registered_preview_cameras[camera_id] then
				registered_preview_cameras[camera_id] = true

				local captured_camera_id = camera_id
				local event_id = string.format("event_register_%s_%s_preview_item_camera", body_size, captured_camera_id)

				self[event_id] = function(instance, camera_unit)
					if instance and instance._preview_camera_by_id then
						instance._preview_camera_by_id[captured_camera_id] = camera_unit
					end

					if instance then
						instance:_unregister_event(event_id)
					end
				end

				self:_register_event(event_id)
			end
		end
	end

	self:_register_event("event_register_cosmetics_preview_character_spawn_point")

	local world_name = CosmeticsInspectViewSettings.world_name
	local world_layer = CosmeticsInspectViewSettings.world_layer
	local world_timer_name = CosmeticsInspectViewSettings.timer_name

	self._world_spawner = UIWorldSpawner:new(world_name, world_layer, world_timer_name, self.view_name)

	local level_name = CosmeticsInspectViewSettings.level_name

	if self._world_spawner then
		self._world_spawner:spawn_level(level_name)
	end
end

CosmeticsInspectView._setup_weapon_preview = function(self, blur, position_offset)
	if not self._weapon_preview then
		local reference_name = "weapon_preview"
		local layer = 10
		local context = {
			draw_background = false,
			ignore_blur = blur or false,
		}
		self._weapon_preview = self:_add_element(ViewElementInventoryWeaponPreview, reference_name, layer, context)

		local allow_rotation = true

		self._weapon_preview:set_force_allow_rotation(allow_rotation)
		local offset = type(position_offset) == "table" and position_offset or {
			-0.2,
			-0.3,
			-0.25,
		}
		self._weapon_preview:center_align(0, offset)
	end
end

CosmeticsInspectView._set_weapon_zoom = function(self, fraction)
	self._weapon_zoom_fraction = fraction

	self:_update_weapon_preview_viewport()
end

CosmeticsInspectView._update_weapon_preview_viewport = function(self)
	local weapon_preview = self._weapon_preview

	if weapon_preview then
		local weapon_zoom_fraction = self._weapon_zoom_fraction or 1
		local use_custom_zoom = true
		local optional_node_name = "p_zoom"
		local optional_pos
		local min_zoom = self._min_zoom
		local max_zoom = self._max_zoom

		weapon_preview:set_weapon_zoom(
			weapon_zoom_fraction,
			use_custom_zoom,
			optional_node_name,
			optional_pos,
			min_zoom,
			max_zoom
		)
	end
end

CosmeticsInspectView._preview_item_func = function(self, item)
	if item then
		if self._weapon_preview then
			local disable_auto_spin = false

			self._weapon_preview:present_item(item, disable_auto_spin, function()
				self:_set_weapon_zoom(self._weapon_zoom_fraction)
			end)
		end

		local visible = true

		self:_set_preview_widgets_visibility(visible)
	end
end

CosmeticsInspectView._start_preview_item = function(self)
	local item = self._preview_item
	local widgets_by_name = self._widgets_by_name
	self._previewed_item = item
	self._spawn_player = true
	self:_stop_previewing()

	if widgets_by_name then
		if widgets_by_name.portrait_preview_panel then
			widgets_by_name.portrait_preview_panel.visible = false
		end
		if widgets_by_name.character_insignia then
			widgets_by_name.character_insignia.visible = false
		end
	end

	if item then
		local item_display_name = item.display_name

		if item_display_name and string.match(item_display_name, "unarmed") then
			return
		end

		local selected_slot = self._selected_slot
		local selected_slot_name = selected_slot and selected_slot.name
		local presentation_profile = self._presentation_profile
		local presentation_loadout = presentation_profile and presentation_profile.loadout

		if presentation_loadout and selected_slot_name then
			presentation_loadout[selected_slot_name] = item
		end

		local animation_slot = ANIMATION_SLOTS_MAP[selected_slot_name]
		local context = self._context

		if animation_slot and context then
			local state_machine = item.state_machine
			local companion_state_machine = item.companion_state_machine
			local item_animation_event = item.animation_event
			local item_face_animation_event = item.face_animation_event
			self._parent = context.parent

			self._disable_zoom = context.disable_zoom or true
			context.state_machine = context.state_machine or state_machine
			context.animation_event = context.animation_event or item_animation_event
			context.face_animation_event = self._previewed_with_gear
				and (context.face_animation_event or item_face_animation_event)
			context.companion_state_machine = context.companion_state_machine or companion_state_machine
			context.companion_animation_event = context.companion_animation_event or item_animation_event

			if self._profile_spawner then
				self._profile_spawner:assign_state_machine(
					context.state_machine,
					context.item_animation_event,
					context.item_face_animation_event
				)

				if companion_state_machine and companion_state_machine ~= "" then
					self._profile_spawner:assign_companion_state_machine(
						context.companion_state_machine,
						context.companion_animation_event
					)
				end
			end

			local animation_event_variable_data = self._animation_event_variable_data

			if animation_event_variable_data and self._profile_spawner then
				local index = animation_event_variable_data.index
				local value = animation_event_variable_data.value

				if self._profile_spawner then
					self._profile_spawner:assign_animation_variable(index, value)
				end
			end

			local companion_animation_event_variable_data = self._companion_animation_event_variable_data

			if companion_animation_event_variable_data and self._profile_spawner then
				local index = companion_animation_event_variable_data.index
				local value = companion_animation_event_variable_data.value

				if self._profile_spawner then
					self._profile_spawner:assign_companion_animation_variable(index, value)
				end
			end

			local prop_item_key = item.prop_item
			local prop_item = prop_item_key and prop_item_key ~= "" and MasterItems.get_item(prop_item_key)

			context.prop_item = context.prop_item or prop_item

			local prop_item_slots = context.prop_item and context.prop_item.slots
			local prop_item_slot = prop_item_slots and prop_item_slots[1]

			if prop_item_slot then
				if presentation_loadout then
					presentation_loadout[prop_item_slot] = context.prop_item
				end

				if self._profile_spawner then
					self._profile_spawner:wield_slot(prop_item_slot)
				end
			end
		end

		self:_set_preview_widgets_visibility(true)

		local property_text = ItemUtils.item_property_text(item, true)
		local restriction_text, present_restriction_text = ItemUtils.restriction_text(item)

		if not present_restriction_text then
			restriction_text = nil
		end

		self.hide_character = false
		local ui_manager = Managers.ui

		if
			ui_manager
			and (
				ui_manager:view_active("penance_overview_view")
				or ui_manager:view_active("inventory_weapon_cosmetics_view")
			)
		then
			if item.item_type == "PORTRAIT_FRAME" then
				if widgets_by_name and widgets_by_name.portrait_preview_panel then
					self._preview_player = false
					self._spawn_player = false
					self._can_preview_with_gear = false
					self.hide_character = true
					self._on_enter_animation_triggered = false
					self._previewed_with_gear = false

					self:_setup_weapon_preview()

					widgets_by_name.portrait_preview_panel.visible = true
					local icon
					if item.texture_resource then
						icon = item.texture_resource
					else
						icon = "content/ui/textures/nameplates/portrait_frames/default"
					end

					local widget = widgets_by_name.portrait_preview_panel
					local portrait_frame_style = widget.style and widget.style.portrait_frame
					local material_values = portrait_frame_style and portrait_frame_style.material_values

					if material_values then
						material_values.portrait_frame_texture = icon
					end
				end
			elseif item.item_type == "CHARACTER_INSIGNIA" then
				if widgets_by_name and widgets_by_name.character_insignia then
					self._preview_player = false
					self._spawn_player = false
					self._can_preview_with_gear = false
					self.hide_character = true
					self._on_enter_animation_triggered = false
					self._previewed_with_gear = false

					self:_setup_weapon_preview()

					local widget = widgets_by_name.character_insignia
					widget.visible = true
					local cb = callback(self, "_cb_set_player_insignia", widget)

					if ui_manager then
						widget.content.insignia_load_id = ui_manager:load_item_icon(item, cb)
					end
				end
			elseif item.item_type == "WEAPON_TRINKET" then
				self._preview_player = false
				self._spawn_player = false
				self._can_preview_with_gear = false
				self.hide_character = true
				self._on_enter_animation_triggered = false
				self._previewed_with_gear = false

				self._weapon_zoom_fraction = -0.45
				self._weapon_zoom_target = -0.45
				self._min_zoom = -0.45
				self._max_zoom = 4

				self:_setup_weapon_preview(nil, {
					-0.5,
					-0.3,
					-0.1,
				})
				local world_spawner = self._weapon_preview and self._weapon_preview._world_spawner

				if world_spawner then
					world_spawner._disable_item_preview_dof = true
				end

				local visual_item = ItemUtils.weapon_trinket_preview_item(item)
				CosmeticsInspectView._preview_item_func(self, visual_item)
			elseif item.item_type == "CHARACTER_TITLE" then
				self._preview_player = false
				self._spawn_player = false
				self._can_preview_with_gear = false
				self._on_enter_animation_triggered = false
				self._previewed_with_gear = false
				self.hide_character = true

				self:_setup_weapon_preview()
			elseif
				item.item_type == "WEAPON_SKIN"
				and (not ui_manager or not ui_manager:view_active("inventory_weapon_cosmetics_view"))
			then
				self._preview_player = false
				self._spawn_player = false
				self._can_preview_with_gear = false
				self.hide_character = true
				self._on_enter_animation_triggered = false
				self._previewed_with_gear = false

				self._weapon_zoom_fraction = -0.45
				self._weapon_zoom_target = -0.45
				self._min_zoom = -0.45
				self._max_zoom = 4

				self:_setup_weapon_preview()
				local visual_item = ItemUtils.weapon_skin_preview_item(item)
				CosmeticsInspectView._preview_item_func(self, visual_item)
			else
				self._preview_player = true
				self._spawn_player = true
				self._can_preview_with_gear = true
				self._on_enter_animation_triggered = true
				self._previewed_with_gear = true
				self.hide_character = false

				self._weapon_zoom_fraction = -0.45
				self._weapon_zoom_target = -0.45
				self._min_zoom = -0.45
				self._max_zoom = 4

				self:_setup_weapon_preview(true)
			end
		end

		local description = item.description and Localize(item.description)

		self:_setup_item_description(description, restriction_text, property_text)
		self:_setup_title(item)
	elseif self._bundle_data then
		local description = self._bundle_data.description or ""

		self:_setup_item_description(description)

		local texture_data = self._bundle_data.image

		if texture_data then
			local url = texture_data.url

			self._image_url = url

			if url and Managers.url_loader then
				Managers.url_loader:load_texture(url)
			end

			local bundle_widget = widgets_by_name and widgets_by_name.bundle_background
			local bundle_style = bundle_widget and bundle_widget.style and bundle_widget.style.bundle
			local material_values = bundle_style and bundle_style.material_values

			if material_values then
				material_values.texture_map = texture_data.texture
			end
		end

		local bundle_type = self._bundle_data.type
		local item_type_localization = bundle_type and UISettings.item_type_localization_lookup[Utf8.upper(bundle_type)]

		local title_item_data = {
			item_type = item_type_localization and Localize(item_type_localization) or "",
			display_name = self._bundle_data.title,
		}

		self:_setup_title(title_item_data, true)
		self:_set_preview_widgets_visibility(true)
	end
end

----------------------------------------------------------------------------------
-- COPIED FROM PENANCES_IMPROVED END ---------------------------------------------
----------------------------------------------------------------------------------

local master_items_get_cached = MasterItems.get_cached
local master_items_get_cached_version = MasterItems.get_cached_version

local function update_master_data(item_instance)
	if MasterItems.update_master_data then
		return MasterItems.update_master_data(item_instance)
	end

	local master_item = rawget(item_instance, "__master_item")
	local item_name = master_item and master_item.name
	local cached_items = master_items_get_cached()
	local cached_master_item = item_name and cached_items and cached_items[item_name]

	if not cached_master_item then
		return false
	end

	rawset(item_instance, "__master_item", cached_master_item)
	rawset(item_instance, "__master_ver", master_items_get_cached_version())

	return true
end

local function _item_plus_overrides(item, gear, gear_id, is_preview_item)
	if not item then
		return nil
	end

	local gearid = math.uuid() or gear_id
	local item_id = item.name or (gear and gear.masterDataInstance and gear.masterDataInstance.id) or "unknown"

	local masterDataInstance = {
		id = item_id,
	}

	local slots = {
		item.slots,
	}

	local __gear = {
		uuid = gearid,
		masterDataInstance = masterDataInstance,
		slots = slots,
	}

	local item_instance = {
		__master_item = item,
		__master_ver = master_items_get_cached_version(),
		__gear = __gear,
		__gear_id = gearid,
		__original_gear_id = is_preview_item and gear_id,
		__is_preview_item = is_preview_item and true or false,
		__locked = true,
	}

	setmetatable(item_instance, {
		__index = function(t, field_name)
			local master_ver = rawget(item_instance, "__master_ver")

			if master_ver ~= master_items_get_cached_version() and not update_master_data(item_instance) then
				Log.error("MasterItems", "[_item_plus_overrides][1] could not update master data with %s", item_id)

				return nil
			end

			if field_name == "gear_id" then
				return rawget(item_instance, "__gear_id")
			end

			if field_name == "gear" then
				return rawget(item_instance, "__gear")
			end

			local master_item = rawget(item_instance, "__master_item")

			if not master_item then
				Log.warning("MasterItemCache", string.format("No master data for item with id %s", item_id))

				return nil
			end

			local field_value = master_item[field_name]

			if field_name == "rarity" and field_value == -1 then
				return nil
			end

			return field_value
		end,
		__newindex = function(t, field_name, value)
			rawset(t, field_name, value)
		end,
		__tostring = function(t)
			local master_item = rawget(item_instance, "__master_item")

			return string.format(
				"master_item: [%s] gear_id: [%s]",
				tostring(master_item and master_item.name),
				tostring(rawget(item_instance, "__gear_id"))
			)
		end,
	})

	if not update_master_data(item_instance) then
		Log.error("MasterItems", "[_item_plus_overrides][2] could not update master data with %s", item_id)

		return nil
	end

	return item_instance
end

-- Add definitions for the new store and wishlist buttons to the weapon cosmetics screen.
local add_definitions = function(definitions)
	if not definitions then
		return
	end

	definitions.scenegraph_definition = definitions.scenegraph_definition or {}
	definitions.widget_definitions = definitions.widget_definitions or {}

	local store_button_size = {
		374,
		76,
	}

	definitions.scenegraph_definition.weapon_store_button = {
		horizontal_alignment = "right",
		parent = "info_box",
		vertical_alignment = "bottom",
		size = store_button_size,
		position = {
			0,
			65,
			1,
		},
	}

	definitions.widget_definitions.weapon_store_button =
		UIWidget.create_definition(ButtonPassTemplates.default_button, "weapon_store_button", {
			gamepad_action = "confirm_pressed",
			visible = false,
			original_text = Utf8.upper(Localize("loc_VLWC_store")),
			hotspot = {},
		})

	local wishlist_button_size = {
		48,
		48,
	}

	definitions.scenegraph_definition.wishlist_button = {
		horizontal_alignment = "right",
		parent = "info_box",
		vertical_alignment = "bottom",
		size = wishlist_button_size,
		position = {
			0,
			0,
			0,
		},
	}

	definitions.widget_definitions.wishlist_button =
		UIWidget.create_definition(ButtonPassTemplates.terminal_button, "wishlist_button", {
			gamepad_action = "confirm_pressed",
			visible = false,
			original_text = Utf8.upper(Localize("loc_VLWC_wishlist")),
			hotspot = {},
		})
	local legend_inputs = definitions.legend_inputs

	if not legend_inputs then
		return
	end

	local inspect_index = #legend_inputs + 1

	for i = 1, #legend_inputs do
		local legend_input = legend_inputs[i]

		if legend_input and legend_input.on_pressed_callback == "cb_on_inspect_pressed" then
			inspect_index = i
		end
	end

	do
		legend_inputs[inspect_index] = {
			on_pressed_callback = "cb_on_inspect_pressed",
			input_action = "hotkey_item_inspect",
			display_name = "loc_VLWC_inspect",
			alignment = "right_alignment",
			visibility_function = function(parent)
				local previewed_item = parent and parent._previewed_item
				local item_types = UISettings.ITEM_TYPES

				if previewed_item and item_types and not previewed_item.empty_item then
					local item_type = previewed_item.item_type

					return item_type == item_types.WEAPON_MELEE
						or item_type == item_types.WEAPON_RANGED
						or item_type == item_types.WEAPON_SKIN
						or item_type == item_types.WEAPON_TRINKET
				end

				return false
			end,
		}
	end
end

mod:hook_require(
	"scripts/ui/views/inventory_weapon_cosmetics_view/inventory_weapon_cosmetics_view_definitions",
	function(definitions)
		add_definitions(definitions)
	end
)

local Archetypes = require("scripts/settings/archetype/archetypes")
local category_button = table.clone(ButtonPassTemplates.menu_panel_button)

category_button[1].style = {
	on_hover_sound = nil,
	on_pressed_sound = nil,
	on_released_sound = nil,
	on_hover_sound = UISoundEvents.tab_secondary_button_hovered,
	on_pressed_sound = UISoundEvents.tab_secondary_button_pressed,
}
local CATEGORY_LAYOUT = {
	{
		display_name = "loc_premium_store_category_title_catalogue",
		sub_category_ids = nil,
		template = nil,
		template = category_button,
		sub_category_ids = {
			"featured",
			"veteran",
			"zealot",
			"psyker",
			"ogryn",
		},
	},
	{
		display_name = "loc_premium_store_category_title_dlc",
		sub_category_ids = nil,
		template = nil,
		template = category_button,
		sub_category_ids = {
			"cryptic",
			"broker",
			"adamant",
			"dauntless",
		},
	},
}
local STORE_LAYOUT = {
	{
		display_name = "loc_premium_store_category_title_featured",
		end_template = nil,
		id = "featured",
		storefront = "premium_store_featured",
		telemetry_name = "featured",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
	},
	{
		display_name = "loc_premium_store_category_skins_title_veteran",
		end_template = nil,
		id = "veteran",
		storefront = "premium_store_skins_veteran",
		telemetry_name = "veteran",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
	},
	{
		display_name = "loc_premium_store_category_skins_title_zealot",
		end_template = nil,
		id = "zealot",
		storefront = "premium_store_skins_zealot",
		telemetry_name = "zealot",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
	},
	{
		display_name = "loc_premium_store_category_skins_title_psyker",
		end_template = nil,
		id = "psyker",
		storefront = "premium_store_skins_psyker",
		telemetry_name = "psyker",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
	},
	{
		display_name = "loc_premium_store_category_skins_title_ogryn",
		end_template = nil,
		id = "ogryn",
		storefront = "premium_store_skins_ogryn",
		telemetry_name = "ogryn",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
	},
	{
		display_name = "loc_premium_store_category_skins_title_adamant",
		end_template = nil,
		id = "adamant",
		require_archetype_ownership = nil,
		storefront = "premium_store_skins_adamant",
		telemetry_name = "adamant",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
		require_archetype_ownership = Archetypes.adamant,
	},
	{
		display_name = "loc_premium_store_category_skins_title_broker",
		end_template = nil,
		id = "broker",
		require_archetype_ownership = nil,
		storefront = "premium_store_skins_broker",
		telemetry_name = "broker",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
		require_archetype_ownership = Archetypes.broker,
	},
	{
		display_name = "loc_premium_store_category_skins_title_cryptic",
		end_template = nil,
		id = "cryptic",
		require_archetype_ownership = nil,
		storefront = "premium_store_skins_cryptic",
		telemetry_name = "cryptic",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
		require_archetype_ownership = Archetypes.cryptic,
	},
	{
		display_name = "loc_premium_store_category_skins_title_dauntless",
		end_template = nil,
		id = "dauntless",
		require_archetype_ownership = nil,
		storefront = "premium_store_skins_dauntless",
		telemetry_name = "dauntless",
		template = nil,
		template = ButtonPassTemplates.terminal_tab_menu_with_divider_button,
		end_template = ButtonPassTemplates.terminal_tab_menu_button,
		require_archetype_ownership = Archetypes.dauntless,
	},
}
local STORE_LAYOUT_BY_ID = {}

for i = 1, #STORE_LAYOUT do
	local store_layout = STORE_LAYOUT[i]

	store_layout.index = i
	STORE_LAYOUT_BY_ID[store_layout.id] = store_layout
end

for i = 1, #CATEGORY_LAYOUT do
	local category_layout = CATEGORY_LAYOUT[i]
	local sub_category_ids = category_layout and category_layout.sub_category_ids

	if sub_category_ids then
		for ii = 1, #sub_category_ids do
			local sub_category_layout = STORE_LAYOUT_BY_ID[sub_category_ids[ii]]

			if sub_category_layout then
				sub_category_layout.category_index = i
				sub_category_layout.index_in_category = ii
			end
		end
	end
end

local opened_store = false

Category_index = 1

StoreView._on_page_index_selected = function(self, page_index, select_element)
	local category_layout = STORE_LAYOUT[self._selected_sub_category_index]
	local category_pages_layout_data = self._category_pages_layout_data

	if not category_layout or not category_pages_layout_data then
		return
	end

	local page_layout = category_pages_layout_data[page_index]

	if not page_layout then
		return
	end

	-- Item search: find the purchase offer and navigate/select
	if not select_element and Selected_purchase_offer and not opened_store then
		opened_store = true

		for i = 1, #category_pages_layout_data do
			local page_data = category_pages_layout_data[i]
			local page_elements = page_data and page_data.elements

			if page_elements then
				for j = 1, #page_elements do
					local page_element = page_elements[j]
					local offer = page_element and page_element.offer

					if offer and offer.offerId == Selected_purchase_offer.offerId then
						if i == page_index then
							select_element = page_element
						else
							self:_on_page_index_selected(i, page_element)
							return
						end
					end
				end
			end
		end
	end

	self:_set_telemetry_name(category_layout.telemetry_name, page_index)

	local previous_page_index = self._selected_page_index

	self._selected_page_index = page_index

	local widgets_by_name = self._widgets_by_name

	if widgets_by_name then
		local left_arrow = widgets_by_name.navigation_arrow_left
		local right_arrow = widgets_by_name.navigation_arrow_right

		if left_arrow then
			left_arrow.content.visible = page_index > 1
		end
		if right_arrow then
			right_arrow.content.visible = page_index < #category_pages_layout_data
		end
	end

	if self._page_panel then
		self._page_panel:set_selected_index(page_index)
	end

	local grid_settings = page_layout.grid_settings
	local elements = page_layout.elements
	local sequence_promise

	if self:_is_animation_active(self._grid_exit_animation_id) then
		sequence_promise = Promise.until_value_is_true(function()
			return self._grid_widgets == nil
		end)
	else
		sequence_promise = Promise.resolved():next(function()
			self:_destroy_current_grid()
		end)
	end

	sequence_promise:next(function()
		self:_setup_grid(elements, grid_settings)

		local grid_widgets = self._grid_widgets
		local image_promises = {}

		if grid_widgets then
			for i = 1, #grid_widgets do
				local grid_widget = grid_widgets[i]

				if grid_widget then
					grid_widget.alpha_multiplier = 0

					local image_promise = grid_widget.config and grid_widget.config._texture_load_promise

					if image_promise then
						image_promises[#image_promises + 1] = image_promise
					end
				end
			end
		end

		local promise

		if #image_promises > 0 then
			promise = Promise.race(Promise.delay(0.5), Promise.all(unpack(image_promises)))
		else
			promise = Promise.resolved()
		end

		promise
			:next(callback(self, "_show_grid_entries", page_index, previous_page_index), function()
				return
			end)
			:next(function()
				if self._destroyed or not self._grid_widgets then
					return
				end

				if select_element and select_element.index then
					self:_set_selected_grid_index(select_element.index)
					StoreView.cb_on_grid_entry_left_pressed(self, nil, select_element)
				end
			end)
	end)
end

mod:hook_safe(CLASS.StoreView, "on_exit", function(self)
	opened_store = false
	Selected_purchase_offer = {}
end)

StoreView._initialize_opening_page = function(self)
	local store_category_index = 1

	-- Go to selected item's category
	if Selected_purchase_offer and Selected_purchase_offer.offerId and Category_index then
		store_category_index = Category_index
	end

	if not STORE_LAYOUT[store_category_index] then
		store_category_index = 1
	end

	local path = {
		sub_category_index = store_category_index,
		page_index = 1,
	}
	local context = self._context
	local target_storefront = context and context.target_storefront

	if target_storefront then
		for i = 1, #STORE_LAYOUT do
			local store_layout = STORE_LAYOUT[i]

			if store_layout and store_layout.storefront == target_storefront then
				path.sub_category_index = i
			end
		end
	end

	self:_open_navigation_path(path)
end

local function items_by_name(entry_array, is_item)
	local _items_by_name = {}

	if entry_array then
		for i = 1, #entry_array do
			local entry = entry_array[i]
			local item = is_item and entry or entry and entry.item
			local name = item and item.name

			if name then
				_items_by_name[name] = entry
			end
		end
	end

	return _items_by_name
end

-- Add  my custom items to layout...
InventoryWeaponCosmeticsView._prepare_layout_data = function(self)
	local tabs_content = self._tabs_content
	local items_by_slot = self._items_by_slot
	local layout_by_slot = {}
	local empty_table = {}

	self._weapon_cosmetic_layouts_by_slot = layout_by_slot

	if not tabs_content or not items_by_slot then
		return
	end

	for i = 1, #tabs_content do
		local tab_content = tabs_content[i]

		if not tab_content then
			break
		end

		local slot_name = tab_content.slot_name
		local item_type = tab_content.item_type
		local items = items_by_slot[slot_name]
		local generate_visual_item_function = tab_content.generate_visual_item_function
		local get_empty_item_function = tab_content.get_empty_item
		local layout_count, layout = 0, {}
		local inventory_items = items and items.items
		local penance_track_items = items and items.penance_track_items
		local store_items = items and items.store_items
		local premium_items = items and items.premium_items
		local selected_slot = ItemSlotSettings[slot_name]
		local achievement_items = self:_achievement_items(slot_name)
		local player = self._preview_player
		local profile = player and player:profile()
		local remove_new_marker_callback = self._parent and callback(self._parent, "remove_new_item_mark")
		local locked_achievement_items_by_name = items_by_name(achievement_items, false)
		local locked_store_items_by_name = items_by_name(store_items, false)
		local locked_penance_track_items_by_name = items_by_name(penance_track_items, false)
		local locked_premium_items_by_name = items_by_name(premium_items, false)

		---------------------------------------------
		local custom_items = (items and items.custom) or empty_table
		--------------------------------------------

		if inventory_items then
			for i = 1, #inventory_items do
				local inventory_item = inventory_items[i]

				if inventory_item then
					local is_empty = inventory_item.empty_item
					local item

					if is_empty then
						item = get_empty_item_function
							and get_empty_item_function(self._selected_item, slot_name, item_type)
					else
						item = inventory_item.item
					end

					if item then
						local item_name = item.name

						local found_achievement = locked_achievement_items_by_name[item_name]

						locked_achievement_items_by_name[item_name] = nil

						local found_store = locked_store_items_by_name[item_name]

						locked_store_items_by_name[item_name] = nil

						local found_penance_track = locked_penance_track_items_by_name[item_name]

						locked_penance_track_items_by_name[item_name] = nil
						locked_premium_items_by_name[item_name] = nil

						local gear_id = item.gear_id
						local is_new = self._context
							and self._context.new_items_gear_ids
							and self._context.new_items_gear_ids[gear_id]
						local visual_item = is_empty and item
							or generate_visual_item_function and generate_visual_item_function(
								item,
								self._selected_item,
								item_type
							)
							or item
						local real_item = not is_empty and item or nil

						layout_count = layout_count + 1
						layout[layout_count] = {
							widget_type = "item_icon",
							is_empty = is_empty,
							item = visual_item,
							real_item = real_item,
							slot = selected_slot,
							achievement = found_achievement,
							penance_track = found_penance_track,
							store = found_store,
							new_item_marker = is_new,
							remove_new_marker_callback = remove_new_marker_callback,
							profile = profile,
							sort_group = is_empty and 0 or 1,
							render_size = {
								256,
								128,
							},
						}
					end
				end
			end
		end

		local has_locked_achievement_item = next(locked_achievement_items_by_name) ~= nil
		local has_locked_penance_track_item = next(locked_penance_track_items_by_name) ~= nil
		local has_locked_store_item = next(locked_store_items_by_name) ~= nil
		local has_locked_premium_item = next(locked_premium_items_by_name) ~= nil

		-- Commented out default adding of locked items, as I want to handle this myself to include commodores...

		layout_count = layout_count + 1

		layout[layout_count] = {
			sort_group = 4,
			widget_type = "divider",
		}

		--[[

	for _, achievement_item in pairs(locked_achievement_items_by_name) do
		local item = achievement_item.item

		if item then
			local visual_item = generate_visual_item_function(achievement_item.item, self._selected_item, item_type)
			--
			layout_count = layout_count + 1
			layout[layout_count] = {
				locked = true,
				sort_group = 5,
				widget_type = "item_icon",
				item = visual_item,
				real_item = achievement_item.item,
				slot = selected_slot,
				achievement = achievement_item,
				render_size = {
					256,
					128,
				},
			}
		end
	end

	for _, penance_track_item in pairs(locked_penance_track_items_by_name) do
		local item = penance_track_item.item

		if item then
			local visual_item = generate_visual_item_function(penance_track_item.item, self._selected_item, item_type)
			
			layout_count = layout_count + 1
			layout[layout_count] = {
				locked = true,
				sort_group = 5,
				widget_type = "item_icon",
				item = visual_item,
				real_item = penance_track_item.item,
				slot = selected_slot,
				penance_track = penance_track_item,
				render_size = {
					256,
					128,
				},
			}
		end
	end

	for _, store_item in pairs(locked_store_items_by_name) do
		local item = store_item.item

		if item then
			local visual_item = generate_visual_item_function(store_item.item, self._selected_item, item_type)

			layout_count = layout_count + 1
			layout[layout_count] = {
				locked = true,
				sort_group = 5,
				widget_type = "item_icon",
				item = visual_item,
				real_item = store_item.item,
				slot = selected_slot,
				store = store_item.item,
				render_size = {
					256,
					128,
				},
			}
		end
	end

		for _, premium_item in pairs(locked_premium_items_by_name) do
			local item = premium_item.item

			if item then
				local visual_item = generate_visual_item_function(premium_item.item, self._selected_item, item_type)

				layout_count = layout_count + 1
				layout[layout_count] = {
					locked = true,
					sort_group = 3,
					widget_type = "item_icon",
					item = visual_item,
					real_item = premium_item.item,
					slot = selected_slot,
					store = premium_item.item,
					premium_offer = premium_item.offer,
					render_size = {
						256,
						128,
					},
				}
			end
		end
	]]

		--------------------------

		-- Check that the custom item is not already included in the layout and add to the layout...
		for _, custom_item in pairs(custom_items) do
			if custom_item and custom_item.item and custom_item.real_item then
				local continue = true
				local skin_name = ""

				-- set rarity to that of the custom item...
				custom_item.item.rarity = custom_item.real_item.rarity

				if custom_item.real_item.__master_item then
					skin_name = custom_item.real_item.__master_item.display_name
				end

				if custom_item.slot_name ~= slot_name then
					--continue = false
				end

				-- Only dedupe against OWNED inventory items. The penance_track/store lists contain
				-- every reward/offer regardless of ownership, so deduping against them would hide
				-- locked penance, commissary and Hestia's Blessings cosmetics entirely.
				for _, default_item in pairs(inventory_items or empty_table) do
					if
						default_item
						and default_item.item
						and default_item.item.__master_item
						and default_item.item.__master_item.display_name == skin_name
					then
						continue = false
					end

					if default_item and default_item.item and default_item.item.display_name == skin_name then
						continue = false
					end
				end

				-- also dedupe against premium items if present
				--[[if premium_items then
					for _, default_item in pairs(premium_items) do
						if
							default_item.item
							and default_item.item.__master_item
							and default_item.item.__master_item.display_name == skin_name
						then
							continue = false
						end

						if default_item.item and default_item.item and default_item.item.display_name == skin_name then
							continue = false
						end
					end
				end]]

				if continue == true then
					layout_count = layout_count + 1
					layout[layout_count] = custom_item
				end
			end
		end

		layout_by_slot[slot_name] = layout

		-------------------------
	end

	self._weapon_cosmetic_layouts_by_slot = layout_by_slot
end

mod.is_unobtainable = function(item)
	if not item then
		return false
	end

	if item.source == "none" then
		return true
	end

	return false
end

-- Override fetch inventory items to include commodore's items...
InventoryWeaponCosmeticsView._fetch_inventory_items = function(self)
	local player_manager = Managers.player
	local player = player_manager and player_manager:local_player(1)
	local character_id = player and player:character_id()
	local data_service = Managers.data_service
	local gear_service = data_service and data_service.gear
	local store_service = data_service and data_service.store
	local penance_service = data_service and data_service.penance_track
	local selected_item = self._selected_item
	local promise_container = self._promise_container
	local promises = {}
	local tabs_content = self._tabs_content
	local empty_table = {}

	if not promise_container or not tabs_content then
		return Promise.resolved()
	end

	for i = 1, #tabs_content do
		local tab_content = tabs_content[i]

		if not tab_content then
			break
		end

		local slot_name = tab_content.slot_name
		local item_type = tab_content.item_type
		local get_empty_item_function = tab_content.get_empty_item
		local get_item_filters_function = tab_content.get_item_filters
		local generate_visual_item_function = tab_content.generate_visual_item_function
		local filter_on_weapon_template = tab_content.filter_on_weapon_template
		local slot_filter, item_type_filter

		if get_item_filters_function then
			slot_filter, item_type_filter = get_item_filters_function(slot_name, item_type)
		end

		----------------------------------------------------------------------------------------

		local custom_items = {}
		custom_items["slot_weapon_skin"] = {}
		custom_items["slot_trinket_1"] = {}

		-- Get all weapon cosmetics...
		local weapon_cosmetics = mod.get_weapon_cosmetic_items(self) or empty_table
		local selected_item_slot = "slot_weapon_skin"

		for _, item in pairs(weapon_cosmetics) do
			-- Add locked cosmetics
			local item = _item_plus_overrides(item)

			local valid = true

			if item and self:_item_valid_by_current_pattern(item) then
				if filter_on_weapon_template then
					valid = self:_item_valid_by_current_pattern(item)
				end

				if valid then
					local first_slot = item.slots and item.slots[1]

					if first_slot and string.find(first_slot, "slot_trinket") then
						selected_item_slot = "slot_trinket_1"
					else
						selected_item_slot = "slot_weapon_skin"
					end

					local continue = true
					local visual_item = generate_visual_item_function
							and generate_visual_item_function(item, selected_item, item_type)
						or item

					local gear_id = item.gear_id
					local is_new = self._context
						and self._context.new_items_gear_ids
						and self._context.new_items_gear_ids[gear_id]
					local remove_new_marker_callback

					if is_new then
						remove_new_marker_callback = self._parent and callback(self._parent, "remove_new_item_mark")
					end

					-- Find if item is in store.
					local purchase_offer = mod.get_item_in_current_commodores(self, gear_id, item.name)
					-- if the source isn't "commodores vestures" yet the item is available in store - set the correct source...
					if purchase_offer and item.source ~= "premium_store" then
						item.source = "premium_store"
					end

					-- Filter out unknown sources
					if not mod:get("show_unobtainable") then
						if mod.is_unobtainable(item) then
							continue = false
						end
					end

					-- find if item is on wishlist
					local item_on_wishlist = mod.is_item_on_wishlist(item.name)

					if continue then
						table.insert(custom_items[selected_item_slot], {
							widget_type = "item_icon",
							sort_group = 5,
							item = visual_item,
							real_item = item,
							slot_name = selected_item_slot,
							new_item_marker = is_new,
							remove_new_marker_callback = remove_new_marker_callback,
							locked = true,
							slot = selected_item_slot,
							purchase_offer = purchase_offer,
							item_on_wishlist = item_on_wishlist,
							render_size = {
								256,
								128,
							},
							source = item.source,
							offer = purchase_offer,
						})
					end
				end
			end
		end

		----------------------------------------------------------------------------------------

		-- Base fetching flows + premium store
		local slot_promises = {}

		-- Inventory
		local inventory_promise = gear_service
				and gear_service:fetch_inventory(character_id, slot_filter, item_type_filter)
			or Promise.resolved()

		slot_promises[#slot_promises + 1] = promise_container:cancel_on_destroy(inventory_promise):next(function(items)
			if self._destroyed then
				return
			end

			local items_data = {}

			if get_empty_item_function then
				items_data[#items_data + 1] = { empty_item = true }
			end

			local equipped_item_name = self:equipped_item_name_in_slot(slot_name)

			for gear_id, item in pairs(items or empty_table) do
				if item then
					local item_name = item.name
					local item_equipped = equipped_item_name == item_name

					if item_equipped then
						if slot_name == "slot_weapon_skin" then
							self._equipped_weapon_skin = item
						else
							self._equipped_weapon_trinket = item
						end
					end

					if self._inventory_items then
						self._inventory_items[#self._inventory_items + 1] = item
					end

					-- Remove purchased items from wishlist on inventory load
					mod.remove_item_from_wishlist(item_name)

					local valid = true
					if filter_on_weapon_template then
						valid = self:_item_valid_by_current_pattern(item)
					end

					if valid then
						items_data[#items_data + 1] = { item = item }
					end
				end
			end

			return Promise.resolved(items_data)
		end)

		-- Credits store (non-premium)
		local credits_promise = store_service and store_service:get_credits_weapon_cosmetics_store()
			or Promise.resolved()

		slot_promises[#slot_promises + 1] = promise_container:cancel_on_destroy(credits_promise):next(function(data)
			local offers = data and data.offers or empty_table
			return self:_parse_store_items(slot_name, offers, {})
		end)

		-- Penance track
		local penance_promise = penance_service and penance_service:get_track(PENANCE_TRACK_ID) or Promise.resolved()

		slot_promises[#slot_promises + 1] = promise_container:cancel_on_destroy(penance_promise):next(function(data)
			local penance_track_items = {}
			local tiers = data and data.tiers

			if tiers then
				for i = 1, #tiers do
					local tier = tiers[i]
					local tier_rewards = tier and tier.rewards

					if tier_rewards then
						for reward_name, reward in pairs(tier_rewards) do
							if reward and reward.type == "item" then
								local reward_item = MasterItems.get_item(reward.id)
								local reward_slots = reward_item and reward_item.slots

								if
									reward_item
									and reward_slots
									and self:_item_valid_by_current_pattern(reward_item)
									and table.find(reward_slots, slot_name)
								then
									penance_track_items[#penance_track_items + 1] = {
										item = reward_item,
										label = Localize("loc_item_source_penance_track"),
									}
								end
							end
						end
					end
				end
			end

			return Promise.resolved(penance_track_items)
		end)

		-- Premium store (new source behavior): collect all archetypes and merge
		local premium_store_promises = {}
		local count = 0

		for _, archetype_data in pairs(Archetypes) do
			if archetype_data then
				count = count + 1

				local archetype_name = archetype_data.name
				local has_premium_store = store_service
					and archetype_name
					and store_service:has_character_premium_store(archetype_name)

				if has_premium_store then
					premium_store_promises[count] = promise_container
						:cancel_on_destroy(store_service:get_character_premium_store(archetype_name))
						:next(function(data)
							-- Empty/unavailable storefronts resolve to nil, guard against that.
							local offers = data and data.offers or {}
							local catalog_validity = data and data.catalog_validity
							local valid_to = catalog_validity and catalog_validity.valid_to

							self._premium_rotation_ends_at = valid_to

							return self:_parse_store_items(slot_name, offers, {})
						end)
				else
					premium_store_promises[count] = Promise.resolved(empty_table)
				end
			end
		end

		slot_promises[#slot_promises + 1] = Promise.all(unpack(premium_store_promises)):next(function(stores)
			local merged_stores = {}

			for i = 1, #stores do
				local store_items = stores[i]

				if type(store_items) == "table" then
					table.merge(merged_stores, store_items)
				end
			end

			return merged_stores
		end)

		-- Consolidate per-tab
		promises[i] = Promise.all(unpack(slot_promises)):next(function(items)
			local newitems = empty_table
			local slot_results = items or empty_table

			if tab_content.slot_name == "slot_weapon_skin" then
				newitems = custom_items["slot_weapon_skin"]
			elseif tab_content.slot_name == "slot_trinket_1" then
				newitems = custom_items["slot_trinket_1"]
			end

			return {
				items = slot_results[1] or empty_table,
				store_items = slot_results[2] or empty_table,
				penance_track_items = slot_results[3] or empty_table,
				premium_items = slot_results[4] or empty_table,
				custom = newitems,
			}
		end)
	end
	return promise_container
		:cancel_on_destroy(Promise.all(unpack(promises)))
		:next(function(items_data)
			self._items_by_slot = {}

			local slot_items_data = items_data or empty_table

			for i = 1, #slot_items_data do
				local tab_content = tabs_content[i]

				if tab_content and tab_content.slot_name then
					self._items_by_slot[tab_content.slot_name] = slot_items_data[i]
				end
			end
		end)
		:catch(function(items_data)
			self._items_by_slot = {}

			local slot_items_data = type(items_data) == "table" and items_data or empty_table

			if type(items_data) == "table" then
				for i = 1, #slot_items_data do
					local rejected = slot_items_data[i]

					if
						type(rejected) == "table"
						and rejected.code
						and Managers.backend
						and Managers.backend:is_retryable_error_code(rejected.code)
					then
						self._refresh_in_seconds = 5
					end
				end

				for i = 1, #slot_items_data do
					local tab_content = tabs_content[i]

					if tab_content and tab_content.slot_name then
						self._items_by_slot[tab_content.slot_name] = slot_items_data[i]
					end
				end
			end
		end)
end
-- Grabs all weapon cosmetic trinkets, skins etc.
mod.get_weapon_cosmetic_items = function(self)
	MasterItems.refresh()

	local weapon_cosmetic_items = {}

	local item_definitions = master_items_get_cached() or {}
	local feature_flags_table = Application.get_feature_flags_table() or {}
	local owned_item_names = {}
	local inventory_items = self._inventory_items or {}

	for i = 1, #inventory_items do
		local master_item = inventory_items[i] and inventory_items[i].__master_item

		if master_item and master_item.name then
			owned_item_names[master_item.name] = true
		end
	end

	for _, item in pairs(item_definitions) do
		repeat
			if not item then
				break
			end

			local slots = item.slots
			local slot = slots and slots[1]

			if slot == "slot_weapon_skin" or slot == "slot_trinket_1" then
				-- filter out skins for wrong weapon types
				if slot == "slot_weapon_skin" then
					local is_item_stripped = true
					local feature_flags = item.feature_flags

					if not feature_flags or table.size(feature_flags) == 0 then
						is_item_stripped = false
					else
						for _, feature_flag in pairs(feature_flags) do
							if feature_flags_table[feature_flag] == true then
								is_item_stripped = false

								break
							end
						end
					end

					if is_item_stripped then
						break
					end

					-- Filter unlocked items
					local locked = not owned_item_names[item.name]

					if locked then
						weapon_cosmetic_items[#weapon_cosmetic_items + 1] = item
					end
				end
				if slot == "slot_trinket_1" then
					weapon_cosmetic_items[#weapon_cosmetic_items + 1] = item
				end
			end
		until true
	end

	return weapon_cosmetic_items
end

-- add my custom functions to the weapons view...
mod:hook_require("scripts/ui/views/inventory_weapon_cosmetics_view/inventory_weapon_cosmetics_view", function(instance)
	instance.cb_on_wishlist_pressed = function(self)
		local item = self._previewed_item
		local master = item and item.__master_item

		if not master or not master.name then
			return
		end

		local widgets_by_name = self._widgets_by_name
		local wishlist_button = widgets_by_name and widgets_by_name.wishlist_button
		local background_gradient = wishlist_button
			and wishlist_button.style
			and wishlist_button.style.background_gradient
		local temp = {
			parent_item = "",
		}
		local already_on_wishlist = false
		local item_type = master.item_type

		if item_type ~= "WEAPON_SKIN" and item_type ~= "WEAPON_TRINKET" then
			return
		end

		temp.name = master.name
		temp.dev_name = master.dev_name
		temp.gearid = item.__gear_id
		temp.display_name = master.display_name

		if item_type == "WEAPON_SKIN" then
			local item_details = ItemUtils.weapon_skin_preview_item(item, true)
			local weapon_family_display_name = item_details and item_details.weapon_family_display_name

			if weapon_family_display_name and weapon_family_display_name.loc_id then
				temp.parent_item = Localize(weapon_family_display_name.loc_id) or ""
			end
		else
			temp.parent_item = Localize("loc_preview_trinket") or ""
		end

		-- Check and remove from wishlist
		if type(wishlisted_items) == "table" then
			for i = #wishlisted_items, 1, -1 do
				local entry = wishlisted_items[i]

				if entry and entry.name == temp.name then
					already_on_wishlist = true
					table.remove(wishlisted_items, i)
					self:_play_sound(UISoundEvents.notification_default_exit)

					if background_gradient then
						background_gradient.default_color = Color.terminal_background_gradient(nil, true)
					end

					local text = Localize(temp.display_name)
						.. " ("
						.. temp.parent_item
						.. ")"
						.. Localize("loc_VLWC_wishlist_removed")

					if Managers.event then
						Managers.event:trigger("event_add_notification_message", "default", text)
					end

					break
				end
			end
		end

		-- Add to wishlist if not already added
		if not already_on_wishlist then
			if type(wishlisted_items) ~= "table" then
				wishlisted_items = {}
			end

			wishlisted_items[#wishlisted_items + 1] = temp

			self:_play_sound(UISoundEvents.notification_default_enter)

			if background_gradient then
				background_gradient.default_color = Color.terminal_text_warning_light(nil, true)
			end

			if temp.display_name then
				local text = Localize(temp.display_name)
					.. " ("
					.. temp.parent_item
					.. ")"
					.. Localize("loc_VLWC_wishlist_added")

				if Managers.event then
					Managers.event:trigger("event_add_notification_message", "default", text)
				end
			end
		end

		mod.set_wishlist()
		mod.update_wishlist_icons(self)
	end

	instance.cb_on_inspect_pressed = function(self)
		local view_name = "cosmetics_inspect_view"
		local previewed_item = self._previewed_item

		if not previewed_item then
			return
		end

		local skin_item = previewed_item.slot_weapon_skin
		local skin_master_item = skin_item and skin_item.__master_item

		if skin_master_item then
			previewed_item = skin_master_item
		end

		local item_type = previewed_item.item_type
		local is_weapon = item_type == "WEAPON_MELEE" or item_type == "WEAPON_RANGED"

		if is_weapon or item_type == "GADGET" then
			view_name = "inventory_weapon_details_view"
		end

		local is_weapon_skin = item_type == "WEAPON_SKIN"
		local visual_item = is_weapon_skin and ItemUtils.weapon_skin_preview_item(previewed_item, true)
			or previewed_item

		if not visual_item then
			return
		end

		local player = self._player and self:_player()
		local real_profile = player and player:profile()
		local player_profile = real_profile and table.clone_instance(real_profile)
		local player_archetype = player_profile and player_profile.archetype
		local archetypes = visual_item.archetypes
		local breeds = visual_item.breeds
		local correct_archetype = not archetypes
			or #archetypes == 0
			or player_archetype ~= nil and table.array_contains(archetypes, player_archetype.name)
		local correct_breed = not breeds
			or #breeds == 0
			or player_archetype ~= nil and table.array_contains(breeds, player_archetype.breed)
		local is_item_supported_on_played_character = correct_archetype and correct_breed

		player_profile = is_item_supported_on_played_character and player_profile
			or ProfileUtils.create_mannequin_profile(visual_item, player_profile)

		if not player_profile then
			return
		end

		local context

		if is_weapon_skin then
			local slots = visual_item.slots
			local slot_name = slots and slots[1]
			local loadout = player_profile.loadout

			if not slot_name or not loadout then
				return
			end

			loadout[slot_name] = visual_item

			local archetype = player_profile.archetype

			if not archetype then
				return
			end

			local inventory_state_machine = archetype.inventory_state_machine
			local animation_event = visual_item.inventory_animation_event or "inventory_idle_default"

			context = {
				profile = player_profile,
				state_machine = inventory_state_machine,
				animation_event = animation_event,
				wield_slot = slot_name,
				preview_with_gear = is_item_supported_on_played_character,
				preview_item = visual_item,
			}
		else
			context = {
				profile = player_profile,
				preview_with_gear = is_item_supported_on_played_character,
				preview_item = previewed_item,
			}
		end

		local ui_manager = Managers.ui

		if ui_manager and not ui_manager:view_active(view_name) then
			ui_manager:open_view(view_name, nil, nil, nil, nil, context)

			self._inpect_view_opened = view_name
		end
	end

	instance.cb_on_weapon_store_pressed = function(self)
		local offer = Selected_purchase_offer

		if offer then
			local player_manager = Managers.player
			local player = player_manager and player_manager:local_player(1)
			local archetype_name = player and player:archetype_name()

			if archetype_name == "veteran" then
				Category_index = 2
			elseif archetype_name == "zealot" then
				Category_index = 3
			elseif archetype_name == "psyker" then
				Category_index = 4
			elseif archetype_name == "ogryn" then
				Category_index = 5
			elseif archetype_name == "adamant" then
				Category_index = 6
			elseif archetype_name == "broker" then
				Category_index = 7
			elseif archetype_name == "cryptic" then
				Category_index = 8
			elseif archetype_name == "dauntless" then
				Category_index = 9
			end

			if CCVI then
				CCVI.Category_index = Category_index
			end

			local ui_manager = Managers.ui

			if ui_manager then
				local context = {
					hub_interaction = true,
				}

				ui_manager:open_view("store_view", nil, nil, nil, nil, context)
			end
		end
	end

	instance._register_button_callbacks = function(self)
		local widgets_by_name = self._widgets_by_name

		if not widgets_by_name then
			return
		end

		local store_button = widgets_by_name.weapon_store_button
		local wishlist_button = widgets_by_name.wishlist_button
		local equip_button = widgets_by_name.equip_button

		if store_button and store_button.content and store_button.content.hotspot then
			store_button.content.hotspot.pressed_callback = callback(self, "cb_on_weapon_store_pressed")
		end
		if wishlist_button and wishlist_button.content and wishlist_button.content.hotspot then
			wishlist_button.content.hotspot.pressed_callback = callback(self, "cb_on_wishlist_pressed")
		end
		if equip_button and equip_button.content and equip_button.content.hotspot then
			equip_button.content.hotspot.pressed_callback = callback(self, "cb_on_equip_pressed")
		end
	end

	instance._setup_sort_options = function(self)
		local item_grid = self._item_grid

		if not item_grid then
			return
		end

		local compare_ascending = ItemUtils.sort_element_key_comparator({
			"<",
			"sort_data",
			ItemUtils.compare_item_name,
		})
		local compare_descending = ItemUtils.sort_element_key_comparator({
			">",
			"sort_data",
			ItemUtils.compare_item_name,
		})

		if not self._sort_options then
			self._sort_options = {}
			self._sort_options[#self._sort_options + 1] = {
				display_name = Localize("loc_inventory_item_grid_sort_title_format_increasing_letters", true, {
					sort_name = Localize("loc_inventory_item_grid_sort_title_name"),
				}),
				sort_function = function(a, b)
					local a_locked, b_locked = a.locked, b.locked

					if not a_locked and b_locked == true then
						return true
					elseif not b_locked and a_locked == true then
						return false
					end

					if
						a.widget_type == "divider" and not b_locked
						or b.widget_type == "divider" and a_locked == true
					then
						return false
					elseif
						a.widget_type == "divider" and b_locked == true
						or b.widget_type == "divider" and not a_locked
					then
						return true
					end

					return compare_ascending(a, b)
				end,
			}
			self._sort_options[#self._sort_options + 1] = {
				display_name = Localize("loc_inventory_item_grid_sort_title_format_decreasing_letters", true, {
					sort_name = Localize("loc_inventory_item_grid_sort_title_name"),
				}),
				sort_function = function(a, b)
					local a_locked, b_locked = a.locked, b.locked

					if not a_locked and b_locked == true then
						return true
					elseif not b_locked and a_locked == true then
						return false
					end

					if
						a.widget_type == "divider" and not b_locked
						or b.widget_type == "divider" and a_locked == true
					then
						return false
					elseif
						a.widget_type == "divider" and b_locked == true
						or b.widget_type == "divider" and not a_locked
					then
						return true
					end

					return compare_descending(a, b)
				end,
			}
		end

		local sort_callback = callback(self, "cb_on_sort_button_pressed")

		item_grid:setup_sort_button(self._sort_options, sort_callback)
	end
end)

-- Grab commodore's offer for selected items... (Used to jump straight to the offer and grab details...)
mod.get_item_in_current_commodores = function(self, gearid, item_name)
	local offers = current_commodores_offers

	if type(offers) ~= "table" then
		return nil
	end

	for i = 1, #offers do
		local offer = offers[i]

		if offer then
			local bundle_info = offer.bundleInfo

			if bundle_info then
				-- For bundles
				for j = 1, #bundle_info do
					local bundle_item = bundle_info[j]
					local description = bundle_item and bundle_item.description

					if description and (description.id == item_name or description.gearid == gearid) then
						return offer
					end
				end
			else
				-- for single items
				local description = offer.description

				if description and (description.id == item_name or description.gearid == gearid) then
					return offer
				end
			end
		end
	end

	return nil
end
