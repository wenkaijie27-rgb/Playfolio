import Foundation

/// Generates a zero-mutation, pure-Ruby preload script for mkxp-z that captures live RGSS1/2/3 dialogue lines
/// to an isolated JSONL file pointed to by `ENV["PLAYFOLIO_DIALOGUE_LOG"]`.
public enum RGSSDialogueHookGenerator {
    public static let scriptFileName = "playfolio_dialogue_hook.rb"
    public static let logFileName = "live_dialogue.jsonl"
    public static let logPathEnvKey = "PLAYFOLIO_DIALOGUE_LOG"

    public static var rubySource: String {
        #"""
# Playfolio Isolated Live Dialogue Hook (RGSS1/2/3)
# Writes compact JSONL lines to ENV["PLAYFOLIO_DIALOGUE_LOG"] with zero mutation to game files.
module PlayfolioDialogueHook
  @last_line = nil

  def self.json_escape(str)
    s = str.to_s.dup
    s.force_encoding("UTF-8") if s.respond_to?(:force_encoding)
    s = s.encode("UTF-8", invalid: :replace, undef: :replace, replace: "") if s.respond_to?(:encode)
    s.gsub!("\\", "\\\\\\\\")
    s.gsub!("\"", "\\\"")
    s.gsub!("\r", "")
    s.gsub!("\n", "\\n")
    s.gsub!("\t", " ")
    s
  rescue
    ""
  end

  def self.emit(text, speaker = nil)
    path = ENV["PLAYFOLIO_DIALOGUE_LOG"]
    return if path.nil? || path.empty?
    clean = text.to_s.strip
    return if clean.empty?
    return if clean == @last_line
    @last_line = clean
    sp = speaker ? "\"#{json_escape(speaker)}\"" : "null"
    line = "{\"speaker\":#{sp},\"text\":\"#{json_escape(clean)}\",\"ts\":#{Time.now.to_f}}\n"
    File.open(path, "a:UTF-8") { |f| f.write(line); f.flush }
  rescue
    nil
  end

  def self.install!
    if defined?(Game_Message) && !Game_Message.instance_methods.include?(:__playfolio_orig_add)
      Game_Message.class_eval do
        if method_defined?(:add)
          alias_method :__playfolio_orig_add, :add
          def add(text)
            __playfolio_orig_add(text)
            begin
              sp = respond_to?(:face_name) ? nil : nil
              PlayfolioDialogueHook.emit(text, sp)
            rescue
            end
          end
        end
      end
    end

    if defined?(Window_Message) && !Window_Message.instance_methods.include?(:__playfolio_orig_refresh)
      Window_Message.class_eval do
        if method_defined?(:refresh)
          alias_method :__playfolio_orig_refresh, :refresh
          def refresh
            __playfolio_orig_refresh
            begin
              if defined?($game_temp) && $game_temp && $game_temp.respond_to?(:message_text)
                PlayfolioDialogueHook.emit($game_temp.message_text)
              end
            rescue
            end
          end
        end
      end
    end
  rescue
    nil
  end
end

begin
  PlayfolioDialogueHook.install!
rescue
end
"""#
    }

    @discardableResult
    public static func writeScript(to configDirectoryURL: URL, fm: FileManager = .default) throws -> (scriptURL: URL, logURL: URL) {
        try fm.createDirectory(at: configDirectoryURL, withIntermediateDirectories: true)
        let scriptURL = configDirectoryURL.appendingPathComponent(scriptFileName, isDirectory: false)
        let logURL = configDirectoryURL.appendingPathComponent(logFileName, isDirectory: false)
        try Data(rubySource.utf8).write(to: scriptURL, options: .atomic)
        // Fresh empty JSONL per launch so stale lines never replay.
        try Data().write(to: logURL, options: .atomic)
        return (scriptURL, logURL)
    }
}
