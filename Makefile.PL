use 5.016000;
use ExtUtils::MakeMaker;

WriteMakefile(
    NAME           => 'URI::XSEscape',
    VERSION_FROM   => 'lib/URI/XSEscape.pm',
    ABSTRACT_FROM  => 'lib/URI/XSEscape.pm',
    LICENSE        => 'mit',
    MIN_PERL_VERSION => 5.016000,
    PREREQ_PM      => {
        'XSLoader'    => 0,
    },
    TEST_REQUIRES  => {
        'Test::More'            => 0,
        'URI::Escape'           => 0,
        'URI::Escape::XS'       => 0,
        'Test::Warnings'        => 0,
        'Test::Fatal'           => 0,
    },
    AUTHOR         => [
        'Vladimir Varlamov (bes.internal@gmail.com)',
        'Gonzalo Diethelm (gonzus@cpan.org)',
        'Sawyer X (xsawyerx@cpan.org)',
    ],
    LIBS           => [''],
    INC            => '-I.',
    OBJECT         => '$(O_FILES)',
    META_MERGE     => {
        'meta-spec' => { version => 2 },
        resources   => {
            repository => {
                type => 'git',
                url  => 'https://github.com/bes-internal/uri-xsescape.git',
                web  => 'https://github.com/bes-internal/uri-xsescape',
            },
        },
    },
);
