import Testing

@testable import LLMBridge

struct LoRAAttachmentTests {
  @Test func peftNamesBecomeModulePaths() {
    #expect(
      LoRAAttachment.modulePath(forKey: "base_model.model.model.visual.blocks.0.attn.qkv.lora_A.weight")
        == "vision_tower.blocks.0.attn.qkv")
    #expect(
      LoRAAttachment.modulePath(forKey: "base_model.model.model.language_model.layers.3.mlp.up_proj.lora_A.weight")
        == "language_model.model.layers.3.mlp.up_proj")
    #expect(
      LoRAAttachment.modulePath(forKey: "base_model.model.model.language_model.layers.3.mlp.up_proj.lora_B.weight") == nil)
    #expect(LoRAAttachment.modulePath(forKey: "lm_head.weight") == nil)
  }
}
