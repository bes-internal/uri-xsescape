on configure => sub {
    requires 'ExtUtils::MakeMaker';
    requires 'perl', '5.014';
};

on test => sub {
    requires 'Test::More';
    requires 'URI::Escape';
    requires 'URI::Escape::XS';
    requires 'Test::Warnings';
    requires 'Test::Fatal';
};
