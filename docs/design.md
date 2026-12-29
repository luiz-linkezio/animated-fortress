# Mod de animações: requisitos e desenho

## Pedido
- Funciona em Linux e Windows, com qualidade superior a Dwarf Actions / Dwarf Walking.
- Resiste a atualizações futuras do jogo. Ação sem animação própria nunca fica parada:
  o personagem e o alvo dão uma tremida leve.

## Desenho (planejado; só o protótipo em `prototype/` existe)
- Animação por membro (pés, pernas, mãos, ombros, tronco, cabeça, arma), não o boneco inteiro inclinado.
- Lua decide: tabela ação → animação, com a tremida como padrão. Ação nova do jogo não exige recompilar.
- Três estados, para a fortaleza inteira não tremer: ação animada; parada de propósito (dormir,
  descansar, à toa); desconhecida, que treme uma vez ao começar. Trabalho conhecido sem animação
  própria usa um movimento genérico.
- Plugin nativo só desenha a pose que o Lua pediu.
- Criaturas sem partes separadas: pulinho ao andar e investida ao atacar.
- Nenhum sprite do jogo vai dentro do mod; os quadros são montados em tempo de execução.

## Limite de compatibilidade
O plugin nativo é preso à versão do DFHack. Depois de uma atualização do jogo, ele precisa ser
recompilado; até lá, deve se desligar com um aviso, sem travar o jogo.
Nenhum renderer nativo garante compatibilidade com toda versão futura.

## A verificar antes do renderer
- Recortar o sprite pronto do jogo em membros (ou ler as camadas em tempo de execução).
- Carregar um módulo nativo pela pasta da Workshop no Linux, de preferência sem ligar ao DFHack,
  para um mesmo binário sobreviver a mais atualizações.
