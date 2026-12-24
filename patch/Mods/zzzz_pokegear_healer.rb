# Pokégear Healer: adds a "Heal Party" button to the Reborn Pokégear.
#
# The button shows up while the player carries the Remote PC and works wherever the
# Remote PC would. The refusal rules are the three guards at the top of the game's
# ItemHandlers::UseInField[:REMOTEPC] (Scripts/ItemEffects.rb), mirrored in
# PokegearHealer.blocked?; keep them in step with that handler.
# Unlike the PC, healing needs no Cell Battery.

module PokegearHealer
  LABEL = "Heal Party".freeze

  # True when the Remote PC would refuse to open.
  def self.blocked?
    $game_variables[:E4_Tracker] > 0 ||
      ($game_switches[:NotPlayerCharacter] && !$game_switches[:InterceptorsWish]) ||
      (Rejuv && $game_variables[650] > 0)
  end

  def self.available?
    !!$PokemonBag && $PokemonBag.pbQuantity(:REMOTEPC) > 0
  end

  # Heals through the game's own pbHealAll, which keeps Nuzlocke mode's rule that
  # fainted Pokémon stay fainted.
  def self.heal_party
    if blocked?
      Kernel.pbMessage(_INTL("Cannot use the party heal function here."))
      return false
    end
    pbHealAll
    pbMEPlay("Pokemon Healing")
    if $Trainer.party.any? { |p| !p.isEgg? && p.hp <= 0 }
      Kernel.pbMessage(_INTL("Your Pokémon were healed. Fainted Pokémon stay fainted."))
    else
      Kernel.pbMessage(_INTL("Your Pokémon were restored to full health!"))
    end
    true
  end
end

RebornHook.around('Scene_Pokegear', :setup, :healer) do |game|
  game.call
  @cmdHeal = -1
  next unless PokegearHealer.available?
  @cmdHeal = @buttons.length
  @buttons[@cmdHeal] = _INTL(PokegearHealer::LABEL)
end

RebornHook.around('Scene_Pokegear', :checkChoice, :healer) do |game|
  next game.call unless @cmdHeal && @cmdHeal >= 0 && @sprites["command_window"].index == @cmdHeal
  pbPlayDecisionSE()
  PokegearHealer.heal_party
end
