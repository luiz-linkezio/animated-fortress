# Mod de animações: requisitos e desenho

## Pedido
- Funciona em Linux e Windows, com qualidade superior a Dwarf Actions / Dwarf Walking.
- Resiste a atualizações futuras do jogo. Ação sem animação própria nunca fica parada:
  o personagem e o alvo dão uma tremida leve.

## Desenho
Só Lua sobre o DFHack, sem plugin nativo (verificado no jogo, Linux, DF 53.18 / DFHack 53.18-r1):
- Um overlay roda depois que o jogo monta o mapa e antes de desenhar, e troca o sprite da unidade
  em `gps.main_viewport.screentexpos*`. Nunca escreve em `unit.texpos` nem em dados do jogo.
- O sprite pronto (32×32, ABGR) é lido de `enabler.textures.raws`, recortado em membros por
  retângulos (`prototype/cut.py`), reposado e registrado com `dfhack.textures.createTile`.
- O plugin oficial `smooth-movement` cancela o deslize quando o sprite muda: o deslize é nosso.
- Ação → animação é uma tabela por **nome** do trabalho. Três estados, para a fortaleza inteira não
  tremer: animada; parada de propósito (dormir, descansar, à toa); desconhecida, que treme uma vez.
- Criaturas sem partes separadas: pulinho ao andar e investida ao atacar.
- Nenhum sprite do jogo vai dentro do mod.

## Compatibilidade
Sem binário: o mesmo código serve Linux e Windows (Windows ainda não testado). Depende de o DFHack
ter versão para o jogo. Se uma estrutura mudar, o mod deve se desligar com um aviso.

## Testar
`testbed/setup.sh` monta o ambiente isolado; `testbed/boot.sh 2` abre o autosave.
`docker exec -w /t/game dfanim ./dfhack-run lua ...` controla o jogo.

## Estado da verificação no jogo (Linux, DF 53.18, 2026-12-29)

- Visto funcionando: andar (deslizamento para o norte), combate real (anão em fúria), um ofício real
  (`Drink`), ataque e ofícios no modo demo.
- Desempenho (region6, 5 min): sem diferença mensurável de FPS com o mod; ~0,14 ms/frame e um
  soluço único de ~65 ms ao ler as imagens de armas.
- Cache por texpos + endereço: 2932 conferências, nenhum conteúdo alterado (sem troca de equipamento).
- `animated-fortress demo`: cada criatura visível executa uma animação, mesmo pausado.
- Não visto: ofício em oficina em jogo real, caminhada em outras direções, outras armas, zoom, Windows.
- Todas as criaturas (`internal/animated/creatures.lua`). O movimento sai do corpo descrito nos raws:
  humanoide (mãos e até 2 pernas; quem voa só conta se for inteligente) usa o esqueleto do anão
  esticado sobre o contorno; com pernas, passos alternados; voador, bate asas; sem pernas, ondula ou
  achata. Ataque dos não humanoides: recua e investe.
- Sprite: o da unidade ou, se ela não tem, o da espécie (`raw.graphics`). Sem isso, falcão, toupeira
  e hamster gigantes ficavam sem animação nenhuma.
- Conferido offline: 581 sprites (o base de cada espécie de folha e unidades capturadas), sem nenhum
  parado nem perdendo corpo (exceto insetos minúsculos, que no jogo são vermin). Povos-animais e
  criaturas geradas são montados pelo jogo e só foram vistos os da fortaleza de teste.
- No jogo: 27 espécies visíveis reconhecidas; besta esquecida, homem-rato e homem-anfíbio
  (teleportados) também; elefante (3x2 tiles) anda sem pedaços fora do lugar. Não vistos: demônios,
  vermin em close (só quadros gerados).
- Arma reconhecida só na mão direita; o contorno de 1 px que o jogo desenha é aceito na comparação.
- Ação sem animação própria (inclusive futuras): executor e alvo tremem; as que ficam paradas estão
  em `QUIET_ACTIONS`.
- O "autosave 1" usado no testbed dá SIGSEGV dentro do jogo ao despausar **com e sem o mod**;
  `region6` é estável.
