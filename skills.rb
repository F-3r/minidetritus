class LoadSkill < RubyLLM::Tool
  description "Loads a Skill by name"

  param :name, desc: "Name of the skill to load (e.g., 'research', 'todo')", required: true
  param :arguments, desc: "Arguments for interpolation, space-separated (e.g., 'arg1 arg2')"

  def execute(name: nil, arguments: "")
    return {error: "Missing required parameter: name"} if name.nil? || name.empty?

    skill_file = LoadSkill.find_skills(name).last
    return {error: "Skill '#{name}' not found"} unless skill_file
    _, frontmatter, body = File.read(skill_file).split("---", 3)
    return {error: "Invalid skill file format"} if body.nil? || body.empty? || frontmatter.nil? || frontmatter.empty?

    interpolated = body.strip.gsub("$ARGUMENTS", arguments.to_s)
    interpolated = interpolated.gsub(/!`([^`]+)`/) { |_match| Bundler.with_unbundled_env { `#{$1}`.chomp } }

    args = arguments.to_s.strip.split(/\s+/)
    args.each_with_index do |arg, i|
      interpolated = interpolated.gsub("$#{i + 1}", arg)
    end
    warn "\n{LoadSkill #{name} #{arguments[0..100]}}" unless ENV["DETRITUS_TEST"]
    interpolated
  rescue => e
    {error: "#{e.class.name} - #{e.message}"}
  end

  def self.find_skills(name)
    Dir.glob(File.expand_path(".mini/skills/#{name}/SKILL.md"))
  end

  def self.list_skills
    skills = find_skills("*")

    skills.map do |path|
      content = File.read(path)
      frontmatter = YAML.safe_load($1) || {} if content =~ /\A---+\s*\n(.*?)\n---+\s*\n/m
      frontmatter ||= {}
      "- #{File.basename(File.dirname(path))}: #{frontmatter["description"]}"
    end.join("\n")
  end
end
