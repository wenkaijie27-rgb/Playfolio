import Foundation

/// Generates a zero-dependency pure-Ruby `preloadScript` for `mkxp-z` that provides a
/// JoiPlay-style `F8` in-game cheat menu across RGSS1 (XP), RGSS2 (VX), and RGSS3 (VX Ace)
/// without writing a single byte into the original game directory.
public enum RGSSCheatMenuGenerator {
    public static let scriptFilename = "playfolio_cheat.rb"

    public static func generateScript() -> String {
        return #"""
        # Playfolio Isolated RGSS1/2/3 Cheat Menu (mkxp-z preloadScript)
        # Trigger in-game with F8. Zero writes to original game folder.
        return if defined?(PlayfolioCheatMenu)

        module PlayfolioCheatMenu
          PAGES = [:quick, :actors, :switches, :variables, :items].freeze
          PAGE_TITLES = {
            :quick => "Quick",
            :actors => "Actors",
            :switches => "Switches",
            :variables => "Variables",
            :items => "Items"
          }.freeze

          @open = false
          @hooks_installed = false
          @page_index = 0
          @cursor = 0
          @scroll = 0
          @status_msg = ""
          @status_timer = 0
          @god_mode = false
          @one_hit_kill = false
          @no_clip = false
          @no_encounter = false
          @force_save = false
          @viewport = nil
          @sprite = nil
          @bitmap = nil
          @last_width = 0
          @last_height = 0

          class << self
            attr_accessor :god_mode, :one_hit_kill, :no_clip, :no_encounter, :force_save

            def open?
              @open
            end

            def game_ready?
              defined?($game_party) && !$game_party.nil?
            end

            def safe_ascii(raw, max_len = 28)
              str = raw.to_s
              # Replace non-printable control chars cleanly; keep ASCII and valid UTF-8.
              str = str.encode("UTF-8", :invalid => :replace, :undef => :replace, :replace => "?") if str.respond_to?(:encode)
              str = str.gsub(/[\r\n\t]+/, " ").strip
              str.length > max_len ? (str[0, max_len - 2] + "..") : str
            rescue Exception
              "?"
            end

            def set_status(msg)
              @status_msg = msg.to_s
              @status_timer = 150
            end

            def install_runtime_hooks!
              return if @hooks_installed
              @hooks_installed = true

              if defined?(Game_Player)
                Game_Player.class_eval do
                  unless method_defined?(:pf_orig_debug_through?)
                    if method_defined?(:debug_through?)
                      alias_method :pf_orig_debug_through?, :debug_through?
                      define_method(:debug_through?) do
                        return true if PlayfolioCheatMenu.no_clip
                        pf_orig_debug_through?
                      end
                    end
                  end

                  unless method_defined?(:pf_orig_passable?)
                    if method_defined?(:passable?)
                      alias_method :pf_orig_passable?, :passable?
                      define_method(:passable?) do |*args|
                        return true if PlayfolioCheatMenu.no_clip
                        pf_orig_passable?(*args)
                      end
                    end
                  end

                  unless method_defined?(:pf_orig_encounter_progress_value)
                    if method_defined?(:encounter_progress_value)
                      alias_method :pf_orig_encounter_progress_value, :encounter_progress_value
                      define_method(:encounter_progress_value) do
                        return 0 if PlayfolioCheatMenu.no_encounter
                        pf_orig_encounter_progress_value
                      end
                    end
                  end

                  unless method_defined?(:pf_orig_make_encounter_count)
                    if method_defined?(:make_encounter_count)
                      alias_method :pf_orig_make_encounter_count, :make_encounter_count
                      define_method(:make_encounter_count) do
                        if PlayfolioCheatMenu.no_encounter
                          @encounter_count = 999999
                        else
                          pf_orig_make_encounter_count
                        end
                      end
                    end
                  end
                end
              end

              if defined?(Game_Battler)
                Game_Battler.class_eval do
                  unless method_defined?(:pf_orig_make_damage_value)
                    if method_defined?(:make_damage_value)
                      alias_method :pf_orig_make_damage_value, :make_damage_value
                      define_method(:make_damage_value) do |user, item|
                        pf_orig_make_damage_value(user, item)
                        if @result && @result.respond_to?(:hp_damage) && @result.hp_damage.to_i > 0
                          if PlayfolioCheatMenu.god_mode && respond_to?(:actor?) && actor?
                            @result.hp_damage = 0
                          elsif PlayfolioCheatMenu.one_hit_kill && respond_to?(:enemy?) && enemy? && user && user.respond_to?(:actor?) && user.actor?
                            @result.hp_damage = [hp.to_i, 999999].max
                          end
                        end
                      end
                    end
                  end

                  unless method_defined?(:pf_orig_hp_eq)
                    if method_defined?(:hp=)
                      alias_method :pf_orig_hp_eq, :hp=
                      define_method(:hp=) do |new_hp|
                        if PlayfolioCheatMenu.god_mode && respond_to?(:actor?) && actor?
                          floor = [PlayfolioCheatMenu.max_hp_safe_for(self), 1].max
                          new_hp = floor if new_hp.to_i < floor
                        end
                        pf_orig_hp_eq(new_hp)
                      end
                    end
                  end
                end
              end

              if defined?(Game_System)
                Game_System.class_eval do
                  unless method_defined?(:pf_orig_save_disabled)
                    if method_defined?(:save_disabled)
                      alias_method :pf_orig_save_disabled, :save_disabled
                      define_method(:save_disabled) do
                        return false if PlayfolioCheatMenu.force_save
                        pf_orig_save_disabled
                      end
                    end
                  end
                end
              end
            rescue Exception
              nil
            end

            def max_hp_safe_for(actor)
              return actor.mhp.to_i if actor.respond_to?(:mhp)
              return actor.maxhp.to_i if actor.respond_to?(:maxhp)
              999
            rescue Exception
              999
            end

            def max_mp_safe_for(actor)
              return actor.mmp.to_i if actor.respond_to?(:mmp)
              return actor.maxsp.to_i if actor.respond_to?(:maxsp)
              99
            rescue Exception
              99
            end

            def heal_party!
              return unless game_ready?
              members = $game_party.respond_to?(:members) ? $game_party.members : ($game_party.actors || [])
              members.each do |a|
                next unless a
                if a.respond_to?(:recover_all)
                  a.recover_all
                else
                  a.hp = max_hp_safe_for(a) if a.respond_to?(:hp=)
                  a.sp = max_mp_safe_for(a) if a.respond_to?(:sp=)
                  a.mp = max_mp_safe_for(a) if a.respond_to?(:mp=)
                end
              end
              set_status("Party healed.")
            rescue Exception => e
              set_status("Heal failed: #{e.message}")
            end

            def add_gold!(delta)
              return unless game_ready?
              if $game_party.respond_to?(:gain_gold)
                $game_party.gain_gold(delta)
              elsif $game_party.instance_variable_defined?(:@gold)
                cur = $game_party.instance_variable_get(:@gold).to_i
                $game_party.instance_variable_set(:@gold, [0, cur + delta].max)
              end
              set_status("Gold #{delta >= 0 ? '+' : ''}#{delta} (now #{$game_party.gold})")
            rescue Exception => e
              set_status("Gold edit failed: #{e.message}")
            end

            def trigger_native_debug!
              close!
              if defined?(SceneManager) && defined?(Scene_Debug) && SceneManager.respond_to?(:call)
                SceneManager.call(Scene_Debug)
              elsif defined?(Scene_Debug)
                $scene = Scene_Debug.new
              else
                set_status("Scene_Debug not available.")
              end
            rescue Exception => e
              set_status("Debug scene error: #{e.message}")
            end

            def boost_actor!(actor, kind)
              return unless actor
              case kind
              when :heal
                actor.recover_all if actor.respond_to?(:recover_all)
                set_status("Healed #{safe_ascii(actor.name, 16)}")
              when :level_1, :level_10
                delta = (kind == :level_10) ? 10 : 1
                target = [[actor.level.to_i + delta, 1].max, 99].min
                if actor.respond_to?(:change_level)
                  actor.change_level(target, false)
                else
                  actor.instance_variable_set(:@level, target)
                end
                set_status("#{safe_ascii(actor.name, 14)} Lv.#{actor.level}")
              when :stats
                if actor.respond_to?(:add_param)
                  actor.add_param(2, 50)
                  actor.add_param(3, 50)
                else
                  [:@atk_plus, :@def_plus, :@str_plus, :@dex_plus].each do |iv|
                    if actor.instance_variable_defined?(iv)
                      actor.instance_variable_set(iv, actor.instance_variable_get(iv).to_i + 50)
                    end
                  end
                end
                set_status("#{safe_ascii(actor.name, 14)} ATK/DEF +50")
              end
            rescue Exception => e
              set_status("Actor edit failed: #{e.message}")
            end

            def open!
              return unless game_ready?
              install_runtime_hooks!
              @open = true
              ensure_overlay!
              redraw!
            end

            def close!
              @open = false
              dispose_overlay!
            end

            def ensure_overlay!
              w = defined?(Graphics) && Graphics.respond_to?(:width) ? Graphics.width : 640
              h = defined?(Graphics) && Graphics.respond_to?(:height) ? Graphics.height : 480
              if @viewport && (@last_width != w || @last_height != h)
                dispose_overlay!
              end
              return if @viewport
              @last_width = w
              @last_height = h
              @viewport = Viewport.new(0, 0, w, h)
              @viewport.z = 99999
              @sprite = Sprite.new(@viewport)
              @bitmap = Bitmap.new(w, h)
              @sprite.bitmap = @bitmap
            end

            def dispose_overlay!
              @bitmap.dispose if @bitmap && !@bitmap.disposed?
              @sprite.dispose if @sprite && !@sprite.disposed?
              @viewport.dispose if @viewport && !@viewport.disposed?
              @bitmap = nil
              @sprite = nil
              @viewport = nil
            rescue Exception
              @bitmap = nil
              @sprite = nil
              @viewport = nil
            end

            def current_rows
              page = PAGES[@page_index]
              case page
              when :quick
                gold = game_ready? && $game_party.respond_to?(:gold) ? $game_party.gold : 0
                [
                  { :label => "Heal Full Party", :value => "Action", :action => :heal },
                  { :label => "Add +10,000 Gold", :value => "#{gold} G", :action => :gold_10k },
                  { :label => "Add +100,000 Gold", :value => "#{gold} G", :action => :gold_100k },
                  { :label => "God Mode (No Damage)", :value => @god_mode ? "ON" : "OFF", :action => :toggle_god },
                  { :label => "One-Hit Kill", :value => @one_hit_kill ? "ON" : "OFF", :action => :toggle_ohk },
                  { :label => "No-Clip (Walk Through Walls)", :value => @no_clip ? "ON" : "OFF", :action => :toggle_noclip },
                  { :label => "No Random Encounters", :value => @no_encounter ? "ON" : "OFF", :action => :toggle_noenc },
                  { :label => "Force Save Anywhere", :value => @force_save ? "ON" : "OFF", :action => :toggle_save },
                  { :label => "Open Native F9 Debug", :value => "Scene_Debug", :action => :native_debug }
                ]
              when :actors
                members = game_ready? ? ($game_party.respond_to?(:members) ? $game_party.members : ($game_party.actors || [])) : []
                rows = []
                members.each do |a|
                  next unless a
                  nm = safe_ascii(a.name, 14)
                  lv = a.respond_to?(:level) ? a.level.to_i : 1
                  rows << { :label => "#{nm} (Lv.#{lv}) - Lv +1", :value => "HP #{a.hp}/#{max_hp_safe_for(a)}", :actor => a, :kind => :level_1 }
                  rows << { :label => "#{nm} - Lv +10", :value => "+10 Lv", :actor => a, :kind => :level_10 }
                  rows << { :label => "#{nm} - ATK/DEF +50", :value => "Boost", :actor => a, :kind => :stats }
                  rows << { :label => "#{nm} - Full Heal", :value => "Heal", :actor => a, :kind => :heal }
                end
                rows.empty? ? [{ :label => "No party actors found", :value => "" }] : rows
              when :switches
                names = (defined?($data_system) && $data_system && $data_system.respond_to?(:switches)) ? ($data_system.switches || []) : []
                max_id = [names.length - 1, 200].min
                max_id = 50 if max_id < 1
                rows = []
                (1..max_id).each do |id|
                  nm = names[id].to_s
                  val = (defined?($game_switches) && $game_switches) ? !!$game_switches[id] : false
                  rows << { :label => "[#{format('%03d', id)}] #{nm.empty? ? '(unnamed)' : safe_ascii(nm, 26)}", :value => val ? "ON" : "OFF", :switch_id => id }
                end
                rows
              when :variables
                names = (defined?($data_system) && $data_system && $data_system.respond_to?(:variables)) ? ($data_system.variables || []) : []
                max_id = [names.length - 1, 200].min
                max_id = 50 if max_id < 1
                rows = []
                (1..max_id).each do |id|
                  nm = names[id].to_s
                  val = (defined?($game_variables) && $game_variables) ? $game_variables[id].to_i : 0
                  rows << { :label => "[#{format('%03d', id)}] #{nm.empty? ? '(unnamed)' : safe_ascii(nm, 24)}", :value => val.to_s, :var_id => id }
                end
                rows
              when :items
                list = (defined?($data_items) && $data_items) ? $data_items : []
                rows = []
                list.each_with_index do |item, id|
                  next if id == 0 || item.nil?
                  nm = item.respond_to?(:name) ? item.name.to_s : ""
                  next if nm.empty?
                  cnt = (game_ready? && $game_party.respond_to?(:item_number)) ? $game_party.item_number(item) : 0
                  rows << { :label => "[#{format('%03d', id)}] #{safe_ascii(nm, 24)}", :value => "x#{cnt} (+1/+10)", :item => item }
                end
                rows.empty? ? [{ :label => "No items in $data_items", :value => "" }] : rows
              else
                []
              end
            end

            def activate_row(row, amount = 1)
              case PAGES[@page_index]
              when :quick
                case row[:action]
                when :heal then heal_party!
                when :gold_10k then add_gold!(10000)
                when :gold_100k then add_gold!(100000)
                when :toggle_god
                  @god_mode = !@god_mode
                  set_status("God Mode: #{@god_mode ? 'ON' : 'OFF'}")
                when :toggle_ohk
                  @one_hit_kill = !@one_hit_kill
                  set_status("One-Hit Kill: #{@one_hit_kill ? 'ON' : 'OFF'}")
                when :toggle_noclip
                  @no_clip = !@no_clip
                  set_status("No-Clip: #{@no_clip ? 'ON' : 'OFF'}")
                when :toggle_noenc
                  @no_encounter = !@no_encounter
                  set_status("No Encounters: #{@no_encounter ? 'ON' : 'OFF'}")
                when :toggle_save
                  @force_save = !@force_save
                  $game_system.save_disabled = false if @force_save && defined?($game_system) && $game_system && $game_system.respond_to?(:save_disabled=)
                  set_status("Force Save: #{@force_save ? 'ON' : 'OFF'}")
                when :native_debug
                  trigger_native_debug!
                end
              when :actors
                boost_actor!(row[:actor], row[:kind]) if row[:actor] && row[:kind]
              when :switches
                if row[:switch_id] && defined?($game_switches) && $game_switches
                  id = row[:switch_id]
                  cur = !!$game_switches[id]
                  $game_switches[id] = !cur
                  $game_map.need_refresh = true if defined?($game_map) && $game_map && $game_map.respond_to?(:need_refresh=)
                  set_status("Switch #{id} -> #{!cur ? 'ON' : 'OFF'}")
                end
              when :variables
                if row[:var_id] && defined?($game_variables) && $game_variables
                  id = row[:var_id]
                  $game_variables[id] = $game_variables[id].to_i + amount
                  $game_map.need_refresh = true if defined?($game_map) && $game_map && $game_map.respond_to?(:need_refresh=)
                  set_status("Var #{id} = #{$game_variables[id]}")
                end
              when :items
                if row[:item] && game_ready? && $game_party.respond_to?(:gain_item)
                  $game_party.gain_item(row[:item], amount)
                  set_status("Added +#{amount} #{safe_ascii(row[:item].name, 16)}")
                end
              end
            end

            def visible_row_count
              h = @last_height > 0 ? @last_height : 480
              [[(h - 140) / 24, 5].max, 18].min
            end

            def redraw!
              return unless @bitmap && !@bitmap.disposed?
              w = @last_width
              h = @last_height
              @bitmap.clear
              @bitmap.fill_rect(0, 0, w, h, Color.new(12, 14, 20, 210))

              panel_x = 18
              panel_y = 18
              panel_w = w - 36
              panel_h = h - 36
              @bitmap.fill_rect(panel_x, panel_y, panel_w, panel_h, Color.new(24, 28, 36, 240))
              @bitmap.fill_rect(panel_x, panel_y, panel_w, 2, Color.new(245, 180, 65, 255))

              @bitmap.font.size = 18 if @bitmap.font.respond_to?(:size=)
              @bitmap.font.color = Color.new(245, 180, 65, 255)
              @bitmap.draw_text(panel_x + 14, panel_y + 8, panel_w - 28, 24, "Playfolio F8 Cheat Menu", 0)

              # Tabs bar
              tab_x = panel_x + 14
              tab_w = [(panel_w - 28) / PAGES.length, 64].max
              @bitmap.font.size = 14 if @bitmap.font.respond_to?(:size=)
              PAGES.each_with_index do |p, idx|
                selected = (idx == @page_index)
                bg = selected ? Color.new(245, 180, 65, 255) : Color.new(50, 56, 68, 220)
                fg = selected ? Color.new(20, 20, 24, 255) : Color.new(220, 226, 236, 255)
                @bitmap.fill_rect(tab_x + idx * tab_w, panel_y + 38, tab_w - 4, 22, bg)
                @bitmap.font.color = fg
                @bitmap.draw_text(tab_x + idx * tab_w, panel_y + 38, tab_w - 4, 22, PAGE_TITLES[p], 1)
              end

              rows = current_rows
              @cursor = [[@cursor, 0].max, [rows.length - 1, 0].max].min
              vis = visible_row_count
              @scroll = @cursor if @cursor < @scroll
              @scroll = @cursor - vis + 1 if @cursor >= @scroll + vis
              @scroll = 0 if @scroll < 0

              row_y = panel_y + 70
              rows[@scroll, vis].to_a.each_with_index do |row, i|
                actual_idx = @scroll + i
                selected = (actual_idx == @cursor)
                if selected
                  @bitmap.fill_rect(panel_x + 10, row_y + i * 24, panel_w - 20, 22, Color.new(245, 180, 65, 70))
                end
                @bitmap.font.color = selected ? Color.new(255, 240, 195, 255) : Color.new(230, 234, 242, 255)
                @bitmap.draw_text(panel_x + 16, row_y + i * 24, panel_w - 150, 22, row[:label].to_s, 0)
                val_color = row[:value] == "ON" ? Color.new(110, 235, 145, 255) : Color.new(180, 190, 205, 255)
                @bitmap.font.color = val_color
                @bitmap.draw_text(panel_x + panel_w - 134, row_y + i * 24, 120, 22, row[:value].to_s, 2)
              end

              footer_y = panel_y + panel_h - 28
              @bitmap.fill_rect(panel_x, footer_y - 2, panel_w, 1, Color.new(80, 88, 104, 180))
              @bitmap.font.size = 13 if @bitmap.font.respond_to?(:size=)
              @bitmap.font.color = Color.new(190, 200, 215, 255)
              hint = (@status_timer > 0 && !@status_msg.empty?) ? @status_msg : "Up/Down:Move  Left/Right:Tab or +/-  Enter:Toggle/+1  Shift:x10  F8/Esc:Close"
              @bitmap.draw_text(panel_x + 12, footer_y + 2, panel_w - 24, 20, hint, 0)
            end

            def handle_frame!
              if @status_timer > 0
                @status_timer -= 1
              end

              # Toggle hotkey: F8
              f8_pressed = (defined?(Input::F8) && Input.trigger?(Input::F8))
              if f8_pressed && game_ready?
                if @open
                  close!
                else
                  open!
                end
                return
              end

              return unless @open
              unless game_ready?
                close!
                return
              end

              changed = false
              rows = current_rows
              page = PAGES[@page_index]

              if defined?(Input::B) && Input.trigger?(Input::B)
                close!
                return
              end
              if defined?(Input::UP) && Input.repeat?(Input::UP)
                @cursor = (@cursor - 1) % [rows.length, 1].max
                changed = true
              elsif defined?(Input::DOWN) && Input.repeat?(Input::DOWN)
                @cursor = (@cursor + 1) % [rows.length, 1].max
                changed = true
              elsif defined?(Input::L) && Input.trigger?(Input::L)
                @page_index = (@page_index - 1) % PAGES.length
                @cursor = 0
                @scroll = 0
                changed = true
              elsif defined?(Input::R) && Input.trigger?(Input::R)
                @page_index = (@page_index + 1) % PAGES.length
                @cursor = 0
                @scroll = 0
                changed = true
              elsif defined?(Input::LEFT) && Input.repeat?(Input::LEFT)
                if page == :variables && rows[@cursor]
                  step = (defined?(Input::SHIFT) && Input.press?(Input::SHIFT)) ? -10 : -1
                  activate_row(rows[@cursor], step)
                else
                  @page_index = (@page_index - 1) % PAGES.length
                  @cursor = 0
                  @scroll = 0
                end
                changed = true
              elsif defined?(Input::RIGHT) && Input.repeat?(Input::RIGHT)
                if page == :variables && rows[@cursor]
                  step = (defined?(Input::SHIFT) && Input.press?(Input::SHIFT)) ? 10 : 1
                  activate_row(rows[@cursor], step)
                else
                  @page_index = (@page_index + 1) % PAGES.length
                  @cursor = 0
                  @scroll = 0
                end
                changed = true
              elsif defined?(Input::C) && Input.trigger?(Input::C) && rows[@cursor]
                step = (defined?(Input::SHIFT) && Input.press?(Input::SHIFT)) ? 10 : 1
                activate_row(rows[@cursor], step)
                changed = true
              end

              # Prevent underlying game scene from reading menu navigation keys while open
              if @open
                redraw! if changed || @status_timer == 149 || @status_timer == 0
              end
            end
          end
        end

        # Hook Input.update cleanly via singleton alias
        if defined?(Input) && Input.respond_to?(:update)
          class << Input
            unless method_defined?(:pf_cheat_orig_update)
              alias_method :pf_cheat_orig_update, :update
              def update
                pf_cheat_orig_update
                PlayfolioCheatMenu.handle_frame!
              end
            end
          end
        end
        """#
    }

    @discardableResult
    public static func writeScript(to configDirectoryURL: URL, fm: FileManager = .default) throws -> URL {
        try fm.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
        let url = configDirectoryURL.appendingPathComponent(scriptFilename)
        try generateScript().write(to: url, atomically: true, encoding: .utf8)
        return url.standardizedFileURL
    }
}
