BEGIN;

ALTER TABLE public.wordle_words
  ADD COLUMN IF NOT EXISTS is_demo_common boolean NOT NULL DEFAULT false;

CREATE INDEX IF NOT EXISTS wordle_words_demo_common_length_idx
  ON public.wordle_words (char_length(word))
  WHERE is_active AND is_demo_common;

-- Clear stale marks so this migration can be rerun without retaining old words.
UPDATE public.wordle_words
   SET is_demo_common = false
 WHERE is_demo_common;

-- Keep guest mode small, predictable, and friendly while leaving the full
-- dictionary available for authenticated games and guess validation.
WITH demo_words(word) AS (
  VALUES
    ('and'), ('are'), ('art'), ('bad'), ('big'), ('can'), ('day'), ('did'), ('dog'), ('for'),
    ('get'), ('got'), ('had'), ('has'), ('her'), ('him'), ('his'), ('how'), ('man'), ('new'),
    ('not'), ('now'), ('off'), ('old'), ('one'), ('our'), ('out'), ('own'), ('put'), ('red'),
    ('run'), ('say'), ('see'), ('she'), ('the'), ('too'), ('two'), ('use'), ('was'), ('way'),
    ('who'), ('why'), ('you'), ('able'), ('back'), ('ball'), ('bank'), ('base'), ('bear'), ('beat'),
    ('best'), ('bill'), ('bird'), ('blue'), ('body'), ('book'), ('born'), ('both'), ('call'), ('came'),
    ('care'), ('case'), ('cash'), ('city'), ('club'), ('cold'), ('come'), ('cook'), ('cool'), ('cost'),
    ('dark'), ('data'), ('date'), ('dawn'), ('dead'), ('deal'), ('dear'), ('deep'), ('desk'), ('does'),
    ('done'), ('door'), ('down'), ('draw'), ('drop'), ('each'), ('early'), ('east'), ('easy'), ('edge'),
    ('else'), ('even'), ('ever'), ('face'), ('fact'), ('fail'), ('fair'), ('fall'), ('farm'), ('fast'),
    ('fear'), ('feel'), ('feet'), ('fell'), ('felt'), ('file'), ('fill'), ('film'), ('find'), ('fine'),
    ('fire'), ('firm'), ('fish'), ('five'), ('flat'), ('flow'), ('food'), ('foot'), ('form'), ('four'),
    ('free'), ('from'), ('full'), ('fund'), ('game'), ('gave'), ('girl'), ('give'), ('glad'), ('goal'),
    ('goes'), ('gold'), ('gone'), ('good'), ('gray'), ('grew'), ('grow'), ('half'), ('hall'), ('hand'),
    ('hang'), ('hard'), ('harm'), ('head'), ('hear'), ('held'), ('help'), ('here'), ('high'), ('hill'),
    ('hold'), ('home'), ('hope'), ('hour'), ('huge'), ('idea'), ('into'), ('iron'), ('item'), ('jane'),
    ('join'), ('jump'), ('just'), ('keep'), ('kept'), ('kind'), ('king'), ('knew'), ('know'), ('lack'),
    ('lady'), ('land'), ('large'), ('later'), ('laugh'), ('learn'), ('least'), ('leave'), ('left'), ('less'),
    ('level'), ('light'), ('limit'), ('line'), ('local'), ('long'), ('look'), ('lost'), ('love'), ('made'),
    ('main'), ('make'), ('many'), ('mark'), ('mean'), ('meet'), ('mile'), ('mind'), ('miss'), ('more'),
    ('most'), ('move'), ('much'), ('must'), ('name'), ('near'), ('need'), ('next'), ('nice'), ('night'),
    ('none'), ('nose'), ('note'), ('nothing'), ('once'), ('only'), ('open'), ('over'), ('page'), ('paid'),
    ('pain'), ('pair'), ('park'), ('part'), ('pass'), ('past'), ('path'), ('peak'), ('pick'), ('plan'),
    ('play'), ('plus'), ('poor'), ('pull'), ('pure'), ('race'), ('rain'), ('raise'), ('read'), ('real'),
    ('rest'), ('rich'), ('ride'), ('right'), ('ring'), ('road'), ('rock'), ('role'), ('room'), ('rose'),
    ('rule'), ('said'), ('same'), ('save'), ('school'), ('seat'), ('seem'), ('seen'), ('self'), ('sell'),
    ('send'), ('sent'), ('ship'), ('shop'), ('shot'), ('show'), ('side'), ('sign'), ('sing'), ('sister'),
    ('size'), ('slow'), ('small'), ('snow'), ('some'), ('song'), ('soon'), ('sort'), ('sound'), ('south'),
    ('space'), ('speak'), ('speed'), ('spend'), ('spent'), ('stand'), ('start'), ('state'), ('stay'), ('step'),
    ('still'), ('stock'), ('stop'), ('store'), ('story'), ('study'), ('such'), ('sure'), ('take'), ('talk'),
    ('tall'), ('team'), ('tell'), ('test'), ('than'), ('that'), ('them'), ('then'), ('there'), ('these'),
    ('they'), ('thing'), ('think'), ('third'), ('those'), ('three'), ('time'), ('times'), ('tiny'), ('today'),
    ('told'), ('took'), ('town'), ('tree'), ('true'), ('turn'), ('under'), ('unit'), ('until'), ('upon'),
    ('value'), ('voice'), ('wait'), ('walk'), ('wall'), ('want'), ('warm'), ('watch'), ('water'), ('week'),
    ('well'), ('went'), ('were'), ('west'), ('what'), ('when'), ('where'), ('which'), ('while'), ('white'),
    ('whole'), ('whose'), ('wife'), ('will'), ('wind'), ('wish'), ('with'), ('woman'), ('word'), ('work'),
    ('world'), ('worry'), ('would'), ('write'), ('year'), ('young'), ('your'),
    ('about'), ('above'), ('after'), ('again'), ('against'), ('almost'), ('along'), ('already'), ('among'), ('around'),
    ('asked'), ('began'), ('being'), ('below'), ('black'), ('blood'), ('board'), ('books'), ('broke'), ('build'),
    ('built'), ('business'), ('called'), ('cannot'), ('change'), ('child'), ('children'), ('class'), ('clear'), ('close'),
    ('common'), ('country'), ('course'), ('cover'), ('create'), ('death'), ('every'), ('family'), ('father'), ('field'),
    ('final'), ('first'), ('follow'), ('found'), ('front'), ('great'), ('green'), ('group'), ('having'), ('heart'),
    ('house'), ('human'), ('important'), ('inside'), ('itself'), ('keeps'), ('known'), ('large'), ('later'), ('learn'),
    ('letter'), ('little'), ('living'), ('local'), ('longer'), ('making'), ('money'), ('mother'), ('music'), ('never'),
    ('number'), ('office'), ('often'), ('order'), ('other'), ('people'), ('place'), ('point'), ('power'), ('problem'),
    ('public'), ('really'), ('reason'), ('right'), ('river'), ('round'), ('second'), ('should'), ('since'), ('something'),
    ('sound'), ('south'), ('special'), ('start'), ('story'), ('strong'), ('system'), ('together'), ('toward'), ('under'),
    ('until'), ('wanted'), ('water'), ('without'), ('wonder'), ('words'), ('world'), ('would'), ('write'), ('young'),
    ('yourself'),
    ('another'), ('between'), ('country'), ('example'), ('family'), ('friends'), ('getting'), ('morning'), ('nothing'), ('outside'),
    ('present'), ('program'), ('reading'), ('because'), ('believe'), ('better'), ('body'), ('change'), ('children'), ('company'),
    ('doesnt'), ('during'), ('enough'), ('everything'), ('following'), ('general'), ('government'), ('however'), ('including'), ('instead'),
    ('interest'), ('kitchen'), ('learned'), ('meeting'), ('million'), ('morning'), ('nothing'), ('parents'), ('perhaps'), ('possible'),
    ('president'), ('question'), ('remember'), ('service'), ('several'), ('should'), ('someone'), ('something'), ('sometimes'), ('started'),
    ('teacher'), ('through'), ('together'), ('tonight'), ('understand'), ('usually'), ('whether'), ('without'), ('working'), ('written'),
    ('yourself'),
    ('anything'), ('beautiful'), ('building'), ('children'), ('community'), ('different'), ('education'), ('everyone'), ('experience'), ('favorite'),
    ('government'), ('important'), ('information'), ('interesting'), ('language'), ('remember'), ('something'), ('sometimes'), ('themselves'), ('understand'),
    ('available'), ('beginning'), ('business'), ('certainly'), ('continued'), ('especially'), ('everything'), ('experience'), ('following'), ('information'),
    ('necessary'), ('political'), ('possible'), ('probably'), ('question'), ('relationship'), ('seemingly'), ('together'), ('traditional'), ('understanding'),
    ('according'), ('additional'), ('although'), ('appropriate'), ('attention'), ('available'), ('certain'), ('consider'), ('continue'), ('described'),
    ('developed'), ('economic'), ('established'), ('evidence'), ('expected'), ('following'), ('generally'), ('including'), ('individual'), ('necessary'),
    ('particular'), ('provided'), ('recently'), ('required'), ('significant'), ('specific'), ('supporting'), ('themselves'), ('therefore'), ('throughout'),
    ('according'), ('activities'), ('alternative'), ('approach'), ('authority'), ('available'), ('background'), ('character'), ('condition'), ('considered'),
    ('development'), ('difference'), ('discussion'), ('effective'), ('environment'), ('essential'), ('financial'), ('generation'), ('individual'), ('organization'),
    ('performance'), ('political'), ('population'), ('position'), ('production'), ('professional'), ('relationship'), ('represented'), ('responsibility'), ('significant'),
    ('administration'), ('conversation'), ('information'), ('international'), ('opportunity'), ('organization'), ('particularly'), ('performance'), ('relationship'), ('responsibility'),
    ('understanding'), ('achievement'), ('availability'), ('celebration'), ('comfortable'), ('communication'), ('conclusion'), ('description'), ('entertainment'), ('explanation'),
    ('immediately'), ('independent'), ('knowledge'), ('management'), ('opportunity'), ('organization'), ('possibility'), ('preparation'), ('recommendation'), ('successful'),
    ('achievement'), ('appropriate'), ('contribution'), ('conversation'), ('development'), ('environment'), ('established'), ('government'), ('immediately'), ('information'),
    ('international'), ('particularly'), ('professional'), ('relationship'), ('responsibility'), ('significant'), ('traditional'), ('understanding'), ('unfortunately'), ('wonderful'),
    ('accountable'), ('application'), ('assistance'), ('background'), ('celebration'), ('combination'), ('comfortable'), ('competition'), ('construction'), ('definition'),
    ('demonstrate'), ('direction'), ('discussion'), ('distribution'), ('educational'), ('entertainment'), ('essentially'), ('experience'), ('fundamental'), ('generation'),
    ('identification'), ('improvement'), ('independent'), ('introduction'), ('management'), ('organization'), ('participation'), ('recommendation'), ('relationship'), ('requirement'),
    ('significant'), ('situation'), ('successful'), ('traditional'), ('transportation'), ('understanding'), ('university'), ('wonderful'), ('communication'), ('responsibility'),
    ('administration'), ('characteristic'), ('concentration'), ('consideration'), ('determination'), ('discovery'), ('establishment'), ('implementation'), ('independent'), ('infrastructure'),
    ('interpretation'), ('leadership'), ('modification'), ('neighborhood'), ('opportunity'), ('organization'), ('presentation'), ('professional'), ('qualification'), ('recommendation'),
    ('relationship'), ('representative'), ('requirement'), ('significant'), ('specifically'), ('transformation'), ('understanding'), ('unfortunately'), ('availability'), ('achievement')
),
candidate_demo_words AS (
  SELECT DISTINCT ww.word
  FROM public.wordle_words AS ww
  JOIN demo_words AS dw ON dw.word = ww.word
  WHERE ww.is_active
),
ranked_demo_words AS (
  SELECT cdw.word,
         pg_catalog.row_number() OVER (
           PARTITION BY pg_catalog.char_length(cdw.word)
           ORDER BY cdw.word
         ) AS length_rank
  FROM candidate_demo_words AS cdw
)
UPDATE public.wordle_words AS ww
   SET is_demo_common = true
  FROM ranked_demo_words AS rdw
 WHERE ww.word = rdw.word
   AND rdw.length_rank <= 100;

CREATE OR REPLACE FUNCTION public.get_wordle_guest_word(p_word_length integer)
RETURNS jsonb
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
DECLARE
  v_word text;
BEGIN
  IF p_word_length IS NULL OR p_word_length NOT BETWEEN 3 AND 10 THEN
    RAISE EXCEPTION 'Invalid word length';
  END IF;

  SELECT ww.word
    INTO v_word
    FROM public.wordle_words AS ww
   WHERE ww.is_active
     AND ww.is_demo_common
     AND pg_catalog.char_length(ww.word) = p_word_length
   ORDER BY pg_catalog.random()
   LIMIT 1;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'No demo words are available for that length';
  END IF;

  RETURN pg_catalog.jsonb_build_object('word', v_word, 'wordLength', p_word_length);
END;
$$;

REVOKE ALL PRIVILEGES
  ON FUNCTION public.get_wordle_guest_word(integer)
  FROM PUBLIC, anon, authenticated;

GRANT EXECUTE
  ON FUNCTION public.get_wordle_guest_word(integer)
  TO service_role;

COMMIT;
