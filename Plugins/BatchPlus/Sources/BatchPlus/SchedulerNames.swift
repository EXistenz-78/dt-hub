/// The schedulers by the number the app sends in `parameters.scheduler` (the ComfyUI names); 0 is the sampler's own.
enum SchedulerNames {
  static let names = ["", "Simple", "SGM Uniform", "Normal", "Karras", "Exponential", "Linear Quadratic", "Beta"]

  static func name(_ number: Int, italian: Bool = L.systemIsItalian) -> String {
    if number == 0 { return L.text(.schedulerOwn, italian: italian) }
    return names.indices.contains(number) ? names[number] : "#\(number)"
  }
}
